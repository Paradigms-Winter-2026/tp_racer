defmodule TpRacerWeb.RoomLive do
  @moduledoc """
  The room screens: waiting room, countdown, the race (every player is a
  roll), waiting for the others, and results.

  Driven by the room server (`TpRacer.Games.Room`): the page joins the room
  from its own LiveView process once connected (the room monitors that
  process, so closing the tab or navigating away leaves the room) and
  re-renders from every `{:room_updated, snapshot}` broadcast. Your own
  typing is tracked with `TpRacer.Games.Progress` and reported to the room
  word by word.
  """
  use TpRacerWeb, :live_view

  import TpRacerWeb.RoomComponents

  alias TpRacer.Games.{Progress, Room}
  alias TpRacerWeb.GuestSession

  @max_players 8
  @word_counts [10, 25, 50, 100]
  @tick_ms 250

  @my_color "#8FE9E1"
  # Everyone else, in the order they joined
  @colors ["#F7B2D0", "#B9A6F5", "#FFE29A", "#EDE7FF", "#F4EBD8", "#B3AACF", "#FFFDF7"]

  @impl true
  def mount(%{"code" => code}, session, socket) do
    code = String.upcase(code)
    player = GuestSession.player(socket.assigns.current_scope, session)

    socket =
      socket
      |> assign(:page_title, "Room #{code}")
      |> assign(:code, code)
      |> assign(:word_counts, @word_counts)
      |> assign(:max_players, @max_players)
      |> assign(:player, player)
      |> assign(:me, %{id: player.id, name: player.name, color: @my_color})
      |> assign(progress: nil, input: "", ticking?: false, results_round: nil)

    # Only the connected LiveView joins: the first (static) render runs in a
    # short-lived process, and the room would see it leave straight away.
    result =
      if connected?(socket) do
        Room.subscribe(code)
        Room.join(code, player)
      else
        case Room.snapshot(code) do
          {:error, _} = error -> error
          snapshot -> {:ok, snapshot}
        end
      end

    case result do
      {:ok, snapshot} ->
        {:ok, apply_snapshot(socket, snapshot)}

      {:error, reason} ->
        {:ok,
         socket
         |> put_flash(:error, join_error(reason))
         |> push_navigate(to: ~p"/")}
    end
  end

  defp join_error(:room_full), do: "That room is full."
  defp join_error(:round_in_progress), do: "That race has already started."
  defp join_error(_not_found), do: "Room not found."

  # -- room updates -----------------------------------------------------------

  @impl true
  def handle_info({:room_updated, snapshot}, socket) do
    {:noreply, apply_snapshot(socket, snapshot)}
  end

  def handle_info(:tick, socket) do
    socket = socket |> assign(:ticking?, false) |> refresh() |> ensure_ticking()
    {:noreply, socket}
  end

  defp apply_snapshot(socket, snapshot) do
    me_id = socket.assigns.player.id
    progress = socket.assigns.progress

    # A new round: start a fresh Progress for its words
    new_round? =
      snapshot.status in [:countdown, :racing] and
        (is_nil(progress) or progress.started_at != snapshot.started_at)

    socket =
      if new_round?,
        do:
          assign(socket, progress: Progress.new(snapshot.words, snapshot.started_at), input: ""),
        else: socket

    socket
    |> assign(:snapshot, snapshot)
    |> assign(:status, snapshot.status)
    |> assign(:host?, snapshot.host_id == me_id)
    |> assign(:word_count, snapshot.word_count)
    |> assign(:words, snapshot.words)
    |> assign(:started_at, snapshot.started_at)
    |> assign(:players, cards(snapshot, me_id))
    |> refresh()
    |> ensure_ticking()
  end

  # Waiting room cards, in join order
  defp cards(snapshot, me_id) do
    for p <- snapshot.players do
      %{
        id: p.id,
        name: p.name,
        color: color(snapshot, p.id, me_id),
        guest?: p.guest,
        host?: p.id == snapshot.host_id
      }
    end
  end

  defp color(_snapshot, id, id), do: @my_color

  defp color(snapshot, id, me_id) do
    index =
      snapshot.players
      |> Enum.reject(&(&1.id == me_id))
      |> Enum.find_index(&(&1.id == id))

    Enum.at(@colors, rem(index || 0, length(@colors)))
  end

  # The countdown and the clock need a redraw a few times a second
  defp ensure_ticking(%{assigns: %{status: status, ticking?: false}} = socket)
       when status in [:countdown, :racing] do
    if connected?(socket) do
      Process.send_after(self(), :tick, @tick_ms)
      assign(socket, :ticking?, true)
    else
      socket
    end
  end

  defp ensure_ticking(socket), do: socket

  # -- events -----------------------------------------------------------------

  @impl true
  def handle_event("set_word_count", %{"count" => count}, socket) do
    case Integer.parse(count) do
      {count, ""} -> Room.set_word_count(socket.assigns.code, count)
      _ -> :error
    end

    {:noreply, socket}
  end

  def handle_event(event, _params, socket) when event in ["start_race", "play_again"] do
    case Room.start_round(socket.assigns.code) do
      {:ok, snapshot} -> {:noreply, apply_snapshot(socket, snapshot)}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Couldn't start the race.")}
    end
  end

  # The type box sends its value as it changes. A value ending in a space
  # submits the word (Progress moves on either way and counts a wrong word
  # as an error).
  def handle_event("type", %{"value" => value}, %{assigns: %{status: :racing}} = socket)
      when is_binary(value) do
    %{progress: before, code: code, player: player} = socket.assigns
    progress = Progress.input(before, value)
    socket = assign(socket, progress: progress, input: progress.input)

    socket =
      cond do
        Progress.finished?(progress) and not Progress.finished?(before) ->
          stats = Progress.stats(progress)

          case Room.finish(code, player.id, %{
                 wpm: stats.wpm,
                 play_ms: stats.play_ms,
                 characters_typed: stats.characters_typed,
                 errors: stats.errors
               }) do
            {:ok, snapshot} -> apply_snapshot(socket, snapshot)
            _ -> socket
          end

        progress.word_index != before.word_index ->
          Room.report_progress(code, player.id, percent_done(progress), my_wpm(socket))
          socket

        true ->
          socket
      end

    {:noreply, refresh(socket)}
  end

  def handle_event("type", _params, socket), do: {:noreply, socket}

  # -- what's on screen -------------------------------------------------------

  # Works out the lanes (countdown/race) or the results (finished)
  defp refresh(%{assigns: %{status: status}} = socket) when status in [:countdown, :racing] do
    %{snapshot: snapshot, words: words, started_at: started_at, me: me} = socket.assigns
    progress = socket.assigns.progress
    elapsed = max(now() - started_at, 0)

    my_ms =
      if progress && progress.finished_at, do: progress.finished_at - started_at, else: elapsed

    lanes =
      for p <- snapshot.players do
        mine? = p.id == me.id

        %{
          id: p.id,
          name: p.name,
          color: color(snapshot, p.id, me.id),
          idx: if(mine?, do: progress.word_index, else: words_done(p.progress, words)),
          wpm: if(mine?, do: my_wpm(socket), else: round(p.wpm)),
          accuracy: if(mine?, do: "#{accuracy(progress)}%"),
          ranking: p.rank
        }
      end

    # You first, then everyone else in join order
    {mine, others} = Enum.split_with(lanes, &(&1.id == me.id))

    assign(socket,
      lanes: mine ++ others,
      my_lane: List.first(mine) || %{wpm: 0, accuracy: "100%", ranking: nil, idx: 0},
      countdown: max(ceil((started_at - now()) / 1000), 0),
      clock: clock(my_ms)
    )
  end

  # Results are fixed when the round ends. Players who leave afterwards drop
  # out of the room's snapshot, but they stay on the results.
  defp refresh(
         %{assigns: %{status: :finished, snapshot: %{started_at: round}, results_round: round}} =
           socket
       ),
       do: socket

  defp refresh(%{assigns: %{status: :finished}} = socket) do
    %{snapshot: snapshot, me: me} = socket.assigns

    rows =
      for p <- snapshot.players do
        finished? = p.rank != nil and p.play_ms != nil

        %{
          id: p.id,
          name: p.name,
          color: color(snapshot, p.id, me.id),
          ranking: p.rank,
          wpm: p.rank && round(p.wpm),
          # Same formula as Progress.stats/1
          accuracy: if(finished?, do: "#{accuracy_pct(p.characters_typed, p.errors)}%"),
          time: if(finished?, do: clock(p.play_ms))
        }
      end

    {ranked, dnf} = Enum.split_with(rows, & &1.ranking)

    assign(socket,
      results: Enum.sort_by(ranked, & &1.ranking),
      dnf: dnf,
      results_round: snapshot.started_at
    )
  end

  defp refresh(socket), do: socket

  defp words_done(percent, words), do: min(floor(percent * length(words) / 100), length(words))

  defp percent_done(%Progress{words: words, word_index: index}),
    do: round(index * 100 / length(words))

  defp my_wpm(%{assigns: %{progress: nil}}), do: 0

  defp my_wpm(%{assigns: %{progress: progress, started_at: started_at}}) do
    correct = max(progress.characters_typed - progress.errors, 0)
    ms = (progress.finished_at || now()) - started_at
    if ms <= 0, do: 0, else: round(correct / 5 / (ms / 60_000))
  end

  defp accuracy(%Progress{characters_typed: 0}), do: 100

  defp accuracy(%Progress{characters_typed: typed, errors: errors}),
    do: accuracy_pct(typed, errors)

  # Same formula as Progress.stats/1: errors are wrong keystrokes among
  # characters_typed, since a wrong word still advances instead of trapping
  # the player, so characters_typed alone can't tell correct from wrong.
  defp accuracy_pct(characters_typed, errors) do
    correct = max(characters_typed - errors, 0)
    max(0, round(correct * 100 / max(characters_typed, 1)))
  end

  defp clock(ms) do
    secs = div(ms, 1000)
    "#{div(secs, 60)}:#{secs |> rem(60) |> Integer.to_string() |> String.pad_leading(2, "0")}"
  end

  defp now, do: System.system_time(:millisecond)

  # -- render ---------------------------------------------------------------

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <:room_header>
        <div id="room-code" class="cham bg-lilac px-4 py-2.5 text-ink">ROOM {@code}</div>
        <%= if @status in [:countdown, :racing] do %>
          <div class="cham bg-panel px-4 py-2.5">
            WPM <span class="text-mint">{@my_lane.wpm}</span>
          </div>
          <div class="cham bg-panel px-4 py-2.5">
            ACC <span class="text-mint">{@my_lane.accuracy}</span>
          </div>
          <div class="cham bg-panel px-4 py-2.5">TIME <span class="text-mint">{@clock}</span></div>
        <% else %>
          <div class="cham bg-panel px-4 py-2.5">
            PLAYERS <span class="text-mint">{length(@players)}/{@max_players}</span>
          </div>
          <.link
            navigate={~p"/"}
            id="leave-room"
            class="cham px-btn bg-panel px-4 py-2.5 text-blush no-underline"
          >
            LEAVE
          </.link>
        <% end %>
      </:room_header>

      <%= case @status do %>
        <% :lobby -> %>
          <.lobby {assigns} />
        <% :finished -> %>
          <.results {assigns} />
        <% _racing -> %>
          <.race {assigns} />
      <% end %>
    </Layouts.app>
    """
  end

  defp lobby(assigns) do
    ~H"""
    <div class="flex flex-1 flex-wrap gap-6">
      <.panel aria-label="Players" class="flex min-w-[320px] flex-1 flex-col gap-[18px] p-6">
        <div class="flex items-baseline justify-between">
          <h1 class="m-0 font-pixel text-base font-normal">WAITING ROOM</h1>
          <.label_text>{@word_count} WORDS PER ROLL</.label_text>
        </div>
        <ul id="players" class="m-0 grid list-none grid-cols-2 gap-4 p-0 md:grid-cols-4">
          <.player_card :for={p <- @players} player={p} me?={p.id == @me.id} />
          <.open_slot :for={_ <- 1..(@max_players - length(@players))//1} />
        </ul>
        <div class="blink mt-auto text-center font-silk text-sm text-blush">
          {if @host?, do: "HIT START WHEN YOU'RE READY", else: "WAITING FOR THE HOST TO START"}
        </div>
      </.panel>

      <div class="flex w-full flex-col gap-5 lg:w-[420px] lg:shrink-0">
        <.panel aria-label="Invite" class="flex flex-col gap-3 p-6">
          <.label_text>INVITE CODE</.label_text>
          <div class="grad font-pixel text-[34px] tracking-[8px]">{@code}</div>
          <div class="flex items-center gap-2.5">
            <div class="cham-s min-w-0 flex-1 truncate bg-night px-3 py-2.5 text-[22px] text-mute">
              {url(~p"/rooms/#{@code}")}
            </div>
            <button
              id="copy-link"
              type="button"
              phx-hook=".CopyLink"
              phx-update="ignore"
              data-url={url(~p"/rooms/#{@code}")}
              class="cham-s px-btn border-0 bg-lilac px-3.5 py-3.5 font-pixel text-[11px] text-ink"
            >
              COPY LINK
            </button>
            <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyLink">
              export default {
                mounted() {
                  this.el.addEventListener("click", () => {
                    navigator.clipboard?.writeText(this.el.dataset.url)
                    this.el.textContent = "COPIED"
                    clearTimeout(this.timer)
                    this.timer = setTimeout(() => this.el.textContent = "COPY LINK", 1200)
                  })
                }
              }
            </script>
          </div>
        </.panel>

        <.panel aria-label="Race settings" class={["flex flex-col gap-3.5 p-6", @host? && "flex-1"]}>
          <.label_text>WORDS PER ROLL{if !@host?, do: " · SET BY HOST"}</.label_text>
          <div role="group" aria-label="Words per roll" class="flex gap-2">
            <button
              :for={count <- @word_counts}
              id={"word-count-#{count}"}
              type="button"
              phx-click="set_word_count"
              phx-value-count={count}
              disabled={!@host?}
              aria-pressed={to_string(count == @word_count)}
              class={[
                "cham-s flex-1 border-0 py-4 font-pixel text-sm",
                @host? && "px-btn",
                if(count == @word_count, do: "bg-mint text-ink", else: "bg-panel text-cream"),
                !@host? && count != @word_count && "opacity-40"
              ]}
            >
              {count}
            </button>
          </div>
          <.button
            :if={@host?}
            id="start-race"
            type="button"
            phx-click="start_race"
            variant="butter"
            size="lg"
            class="mt-auto"
          >
            <.arrow scale={3} /> START RACE
          </.button>
        </.panel>
      </div>
    </div>
    """
  end

  defp race(assigns) do
    ~H"""
    <.panel aria-label="Race" class="flex flex-col gap-[18px] overflow-hidden px-6 pt-5 pb-6">
      <div class="flex justify-between pr-5 pl-[176px] font-silk text-sm text-dim">
        <span class="flex items-center gap-2"><.arrow dir="left" /> TEAR FROM HERE</span>
        <span class="flex items-center gap-2">FINISH <.arrow /></span>
      </div>
      <.lane
        :for={lane <- @lanes}
        player={lane}
        words={@words}
        me?={lane.id == @me.id}
        input={@input}
      />
    </.panel>

    <%= cond do %>
      <% @status == :countdown -> %>
        <div class="flex items-center gap-3.5">
          <label
            for="type-box-locked"
            class="flex shrink-0 items-center gap-2.5 font-pixel text-xs text-mint"
          >
            TYPE <.arrow />
          </label>
          <input
            id="type-box-locked"
            type="text"
            disabled
            placeholder="type the words above"
            class="cham box-border h-16 flex-1 border-4 border-mint bg-ink px-5 font-term text-4xl text-[#FFF6E6] opacity-60"
          />
        </div>
        <div
          id="countdown"
          aria-live="assertive"
          class="fixed inset-0 z-40 flex items-center justify-center bg-ink/60"
        >
          <div class="grad pop font-pixel text-[170px] leading-none">
            {if @countdown > 0, do: @countdown, else: "GO!"}
          </div>
        </div>
      <% @my_lane.ranking -> %>
        <div
          id="finished-bar"
          class="cham flex flex-wrap items-center justify-between gap-5 bg-butter px-7 py-[22px] text-ink"
        >
          <div class="font-pixel text-lg">
            FLUSHED! {ordinal(@my_lane.ranking)} · {@my_lane.wpm} WPM · {@my_lane.accuracy}
          </div>
          <div id="waiting-for-others" class="blink font-silk text-base">
            WAITING FOR THE OTHERS TO FINISH
          </div>
        </div>
      <% true -> %>
        <div class="flex items-center gap-3.5">
          <label
            for="type-box"
            class="flex shrink-0 items-center gap-2.5 font-pixel text-xs text-mint"
          >
            TYPE <.arrow />
          </label>
          <input
            id="type-box"
            type="text"
            phx-hook=".TypeBox"
            phx-update="ignore"
            autocomplete="off"
            autocapitalize="off"
            autocorrect="off"
            spellcheck="false"
            placeholder="type the words above"
            class="cham box-border h-16 flex-1 border-4 border-mint bg-ink px-5 font-term text-4xl text-[#FFF6E6]"
          />
          <script :type={Phoenix.LiveView.ColocatedHook} name=".TypeBox">
            // Sends the box to the server as you type. A space submits the word
            // and the box clears straight away for the next one (the server
            // moves on either way), so fast typing isn't held up by the reply.
            export default {
              mounted() {
                this.el.focus()
                this.el.addEventListener("input", () => {
                  const value = this.el.value
                  // A space on an empty box would skip a word, so ignore it
                  if (value !== "" && value.trim() === "") { this.el.value = ""; return }
                  const space = value.indexOf(" ")
                  if (space === -1) { this.pushEvent("type", {value}); return }
                  const word = value.slice(0, space)
                  const rest = value.slice(space + 1).trimStart()
                  this.el.value = rest
                  if (word !== "") this.pushEvent("type", {value: word + " "})
                  if (rest !== "") this.pushEvent("type", {value: rest})
                })
              }
            }
          </script>
        </div>
    <% end %>
    """
  end

  defp results(assigns) do
    finishers = Enum.filter(assigns.results, & &1.ranking)
    last_rank = if length(finishers) > 1, do: finishers |> Enum.map(& &1.ranking) |> Enum.max()
    rows = assigns.results ++ assigns.dnf
    mine = Enum.find(rows, &(&1.id == assigns.me.id))
    assigns = assign(assigns, last_rank: last_rank, mine: mine, rows: rows)

    ~H"""
    <div class="flex flex-1 flex-wrap gap-6">
      <.panel aria-label="Results" class="flex min-w-[320px] flex-1 flex-col gap-3.5 p-6">
        <div class="flex items-baseline justify-between">
          <h1 class="m-0 font-pixel text-base font-normal">RESULTS</h1>
          <.label_text>{@word_count} WORDS PER ROLL</.label_text>
        </div>
        <div class="grid grid-cols-[64px_96px_1fr_110px_90px_80px] gap-4 px-4 font-silk text-[13px] text-dim">
          <span>PLACE</span><span></span><span>PLAYER</span>
          <span class="text-right">WPM</span><span class="text-right">ACC</span><span class="text-right">TIME</span>
        </div>
        <ol id="results" class="m-0 flex list-none flex-col gap-2.5 p-0">
          <.result_row
            :for={p <- @rows}
            player={p}
            me?={p.id == @me.id}
            last?={p.ranking != nil and p.ranking == @last_rank}
          />
        </ol>
      </.panel>

      <aside class="flex w-full flex-col gap-6 lg:w-[360px] lg:shrink-0">
        <.panel aria-label="Your race" class="flex flex-1 flex-col items-center gap-3.5 p-6">
          <div class="flex flex-1 flex-col items-center justify-center gap-[22px] py-4">
            <.result_sprite
              player={@mine}
              last?={@mine.ranking != nil and @mine.ranking == @last_rank}
              big
              class="bob"
            />
            <div id="my-place" class="grad font-pixel text-[28px] tracking-[2px]">
              {if @mine.ranking, do: "#{ordinal(@mine.ranking)} PLACE", else: "DNF"}
            </div>
          </div>
          <div class="grid w-full grid-cols-3 gap-2.5">
            <.stat_tile label="WPM" value={@mine.wpm || "—"} size="sm" />
            <.stat_tile label="ACC" value={@mine.accuracy || "—"} size="sm" />
            <.stat_tile label="TIME" value={@mine.time || "—"} size="sm" />
          </div>
        </.panel>
        <.button
          :if={@host?}
          id="play-again"
          type="button"
          phx-click="play_again"
          variant="butter"
          size="lg"
        >
          <.arrow scale={3} /> PLAY AGAIN
        </.button>
        <div :if={!@host?} class="blink text-center font-silk text-sm text-blush">
          WAITING FOR THE HOST
        </div>
      </aside>
    </div>
    """
  end
end
