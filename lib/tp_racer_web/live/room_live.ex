defmodule TpRacerWeb.RoomLive do
  @moduledoc """
  The room screens: waiting room, countdown, the race (Race B: every player
  is a roll), waiting for the others, and results.

  UI only for now. Everything runs on demo data inside this LiveView: three
  bots race at fixed speeds and your typing is checked locally, so the whole
  flow can be clicked through. The backend hookup should replace the demo
  state (see TODO(backend) notes) with the room server's snapshot and
  `TpRacer.Games.Progress`.

  Jump straight to a screen with `?view=`:

    * `lobby` (default, you're the host), `lobby_guest`
    * `countdown`, `race`, `waiting`
    * `results` (you won), `results_last` (you came last)
  """
  use TpRacerWeb, :live_view

  import TpRacerWeb.RoomComponents

  alias TpRacer.Games.{Player, Words}
  alias TpRacerWeb.GuestSession

  @max_players 8
  @word_counts [10, 25, 50, 100]
  @countdown_ms 3_000
  @tick_ms 250

  # Demo opponents: name, colour and a steady typing speed
  @bots [
    %{
      id: "bread",
      name: "bread",
      color: "#F7B2D0",
      target_wpm: 62,
      accuracy: "96%",
      guest?: false
    },
    %{
      id: "dough",
      name: "dough",
      color: "#B9A6F5",
      target_wpm: 48,
      accuracy: "95%",
      guest?: false
    },
    %{
      id: "guest-3f9a",
      name: "guest-3f9a",
      color: "#FFE29A",
      target_wpm: 38,
      accuracy: "88%",
      guest?: true
    }
  ]

  @impl true
  def mount(%{"code" => code}, session, socket) do
    # The real player (signed-in user or session guest), for the backend hookup
    player = GuestSession.player(socket.assigns.current_scope, session)

    {:ok,
     socket
     |> assign(:page_title, "Room #{code}")
     |> assign(:code, String.upcase(code))
     |> assign(:word_counts, @word_counts)
     |> assign(:max_players, @max_players)
     |> assign(:player, player)
     |> assign(:me, me(player))
     |> assign(:word_count, 25)
     |> assign(:dnf, [])}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, demo(socket, Map.get(params, "view", "lobby"))}
  end

  # -- demo states --------------------------------------------------------

  defp demo(socket, "lobby_guest"), do: socket |> assign(:host?, false) |> to_lobby()
  defp demo(socket, "countdown"), do: socket |> assign(:host?, true) |> start_countdown()

  defp demo(socket, "race") do
    socket |> assign(:host?, true) |> start_race(now() - 1)
  end

  defp demo(socket, "waiting") do
    # You've just finished; the bots are still going.
    socket
    |> assign(:host?, true)
    |> start_race(now() - 8_000)
    |> then(fn s ->
      words = s.assigns.words

      assign(s,
        idx: length(words),
        typed: Words.character_count(words),
        errors: 2,
        finished_at: now() - 200
      )
    end)
    |> refresh()
  end

  defp demo(socket, "results"), do: socket |> assign(:host?, true) |> demo_results(:won)
  defp demo(socket, "results_last"), do: socket |> assign(:host?, false) |> demo_results(:last)
  defp demo(socket, _lobby), do: socket |> assign(:host?, true) |> to_lobby()

  defp to_lobby(socket) do
    socket
    |> assign(status: :lobby, idx: 0, input: "", started_at: nil, finished_at: nil, dnf: [])
    |> assign(:players, lobby_players(socket.assigns.me, socket.assigns.host?))
  end

  defp lobby_players(me, host?) do
    bots =
      @bots
      |> Enum.with_index()
      |> Enum.map(fn {bot, i} -> Map.put(bot, :host?, not host? and i == 0) end)

    [Map.put(me, :host?, host?) | bots]
  end

  defp start_countdown(socket) do
    socket
    |> assign(:players, lobby_players(socket.assigns.me, socket.assigns.host?))
    |> assign(:words, Words.random(socket.assigns.word_count))
    |> assign(status: :countdown, idx: 0, input: "", typed: 0, errors: 0, finished_at: nil)
    |> assign(:started_at, now() + @countdown_ms)
    |> assign(:dnf, [])
    |> schedule_tick()
    |> refresh()
  end

  defp start_race(socket, started_at) do
    socket
    |> assign(:players, lobby_players(socket.assigns.me, socket.assigns.host?))
    |> assign(:words, Words.random(socket.assigns.word_count))
    |> assign(status: :racing, idx: 0, input: "", typed: 0, errors: 0, finished_at: nil)
    |> assign(:started_at, started_at)
    |> assign(:dnf, [])
    |> schedule_tick()
    |> refresh()
  end

  defp demo_results(socket, outcome) do
    me = socket.assigns.me

    {my_rank, my_stats} =
      case outcome do
        :won -> {1, %{wpm: 94, accuracy: "98%", time: "0:19"}}
        :last -> {4, %{wpm: 31, accuracy: "85%", time: "0:58"}}
      end

    bot_ranks = if outcome == :won, do: [2, 3, 4], else: [1, 2, 3]
    bot_times = ["0:24", "0:31", "0:39"]

    bots =
      for {{bot, rank}, time} <- Enum.zip(Enum.zip(@bots, bot_ranks), bot_times) do
        bot
        |> Map.merge(%{ranking: rank, wpm: bot.target_wpm, time: time, host?: false})
      end

    results =
      [Map.merge(me, Map.put(my_stats, :ranking, my_rank)) | bots]
      |> Enum.sort_by(& &1.ranking)

    dnf = [
      %{
        id: "slowpoke",
        name: "slowpoke",
        color: "#B3AACF",
        ranking: nil,
        wpm: nil,
        accuracy: nil,
        time: nil
      }
    ]

    socket
    |> assign(:players, lobby_players(me, socket.assigns.host?))
    |> assign(status: :finished, results: results, dnf: dnf)
  end

  # -- events ---------------------------------------------------------------

  @impl true
  def handle_event("set_word_count", %{"count" => count}, %{assigns: %{host?: true}} = socket) do
    # TODO(backend): Room.set_word_count/3
    {:noreply, assign(socket, :word_count, String.to_integer(count))}
  end

  def handle_event("start_race", _params, %{assigns: %{host?: true}} = socket) do
    # TODO(backend): Room.start_round/2; the countdown comes from the room snapshot.
    {:noreply, start_countdown(socket)}
  end

  def handle_event("play_again", _params, %{assigns: %{host?: true}} = socket) do
    {:noreply, start_countdown(socket)}
  end

  # Typing. The hook sends "type" as the box changes and "submit_word" on space.
  # TODO(backend): feed these through Progress.input/3 and report to the room.
  def handle_event("type", %{"value" => value}, %{assigns: %{status: :racing}} = socket) do
    %{words: words, idx: idx, input: input} = socket.assigns
    word = Enum.at(words, idx)

    socket =
      socket
      |> assign(
        :typed,
        socket.assigns.typed + max(String.length(value) - String.length(input), 0)
      )
      |> assign(:errors, socket.assigns.errors + new_mistakes(input, value, word))

    if idx == length(words) - 1 and value == word do
      {:reply, %{clear: true}, socket |> advance() |> refresh()}
    else
      {:reply, %{clear: false}, socket |> assign(:input, value) |> refresh()}
    end
  end

  def handle_event("submit_word", %{"value" => value}, %{assigns: %{status: :racing}} = socket) do
    if value == Enum.at(socket.assigns.words, socket.assigns.idx) do
      {:reply, %{ok: true},
       socket |> assign(:typed, socket.assigns.typed + 1) |> advance() |> refresh()}
    else
      {:reply, %{ok: false}, socket}
    end
  end

  def handle_event(event, _params, socket) when event in ["type", "submit_word"] do
    {:reply, %{ok: false, clear: false}, socket}
  end

  defp advance(socket) do
    idx = socket.assigns.idx + 1
    finished_at = if idx == length(socket.assigns.words), do: now()
    assign(socket, idx: idx, input: "", finished_at: finished_at)
  end

  # Letters typed this change that don't match the word
  defp new_mistakes(old, new, word) do
    new
    |> String.graphemes()
    |> Enum.with_index()
    |> Enum.count(fn {ch, i} -> i >= String.length(old) and ch != String.at(word || "", i) end)
  end

  # -- clock ----------------------------------------------------------------

  @impl true
  def handle_info(:tick, socket) do
    socket = refresh(socket)

    socket =
      case socket.assigns do
        %{status: :countdown, started_at: started_at} ->
          if now() >= started_at, do: assign(socket, :status, :racing), else: socket

        %{status: :racing, lanes: lanes} ->
          if Enum.all?(lanes, & &1.ranking), do: finish_race(socket), else: socket

        _ ->
          socket
      end

    {:noreply,
     if(socket.assigns.status in [:countdown, :racing], do: schedule_tick(socket), else: socket)}
  end

  defp schedule_tick(socket) do
    if connected?(socket), do: Process.send_after(self(), :tick, @tick_ms)
    socket
  end

  defp finish_race(socket) do
    results =
      socket.assigns.lanes
      |> Enum.sort_by(& &1.ranking)

    assign(socket, status: :finished, results: results)
  end

  # Works out everyone's place in the race at this moment
  defp refresh(%{assigns: %{status: status}} = socket) when status in [:countdown, :racing] do
    %{words: words, started_at: started_at, idx: idx, me: me} = socket.assigns
    total_chars = Words.character_count(words)
    elapsed = max(now() - started_at, 0)

    my_ms =
      if socket.assigns.finished_at, do: socket.assigns.finished_at - started_at, else: elapsed

    me_lane =
      Map.merge(me, %{
        idx: idx,
        wpm: wpm(Words.character_count(Enum.take(words, idx)), my_ms),
        accuracy: "#{accuracy(socket.assigns)}%",
        time: clock(my_ms),
        finish_ms: socket.assigns.finished_at && my_ms
      })

    bot_lanes =
      for bot <- @bots do
        finish_ms = div(total_chars * 60_000, bot.target_wpm * 5)
        frac = min(elapsed / finish_ms, 1.0)

        Map.merge(bot, %{
          idx: floor(frac * length(words)),
          wpm: if(elapsed > 0, do: bot.target_wpm, else: 0),
          time: clock(finish_ms),
          finish_ms: if(frac >= 1.0, do: finish_ms)
        })
      end

    lanes = [me_lane | bot_lanes]

    order =
      lanes
      |> Enum.filter(& &1.finish_ms)
      |> Enum.sort_by(& &1.finish_ms)
      |> Enum.map(& &1.id)

    lanes =
      Enum.map(lanes, fn lane ->
        rank = Enum.find_index(order, &(&1 == lane.id))
        Map.put(lane, :ranking, rank && rank + 1)
      end)

    assign(socket,
      lanes: lanes,
      my_lane: hd(lanes),
      countdown: max(ceil((started_at - now()) / 1000), 0),
      clock: clock(min(elapsed, my_ms))
    )
  end

  defp refresh(socket), do: socket

  defp wpm(_chars, ms) when ms <= 0, do: 0
  defp wpm(chars, ms), do: round(chars / 5 / (ms / 60_000))

  defp accuracy(%{typed: 0}), do: 100

  defp accuracy(%{typed: typed, errors: errors}),
    do: max(0, round((typed - errors) / typed * 100))

  defp clock(ms) do
    secs = div(ms, 1000)
    "#{div(secs, 60)}:#{secs |> rem(60) |> Integer.to_string() |> String.pad_leading(2, "0")}"
  end

  defp now, do: System.system_time(:millisecond)

  # The demo lanes and DOM ids still key "you" as "me".
  # TODO(backend): use `player.id` once the room server supplies the players.
  defp me(%Player{} = player),
    do: %{id: "me", name: player.name, color: "#8FE9E1", guest?: Player.guest?(player)}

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
            ▸ START RACE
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
        <span>◂ TEAR FROM HERE</span><span>FINISH ▸</span>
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
            TYPE <.type_arrow />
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
            TYPE <.type_arrow />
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
            // Sends the box to the server as you type. A space submits the word:
            // the box clears if it was right and keeps the word if it wasn't.
            export default {
              mounted() {
                this.el.focus()
                this.el.addEventListener("input", () => {
                  const value = this.el.value
                  if (value.endsWith(" ")) {
                    const word = value.trim()
                    if (word === "") { this.el.value = ""; return }
                    this.pushEvent("submit_word", {value: word}, (reply) => {
                      this.el.value = reply.ok ? "" : word
                      this.pushEvent("type", {value: this.el.value})
                    })
                  } else {
                    this.pushEvent("type", {value}, (reply) => {
                      if (reply.clear) this.el.value = ""
                    })
                  }
                })
              }
            }
          </script>
        </div>
    <% end %>
    """
  end

  defp type_arrow(assigns) do
    ~H"""
    <svg class="px block" width="6" height="10" viewBox="0 0 3 5" aria-hidden="true">
      <path fill="currentColor" d="M0 0h1v5H0zM1 1h1v3H1zM2 2h1v1H2z" />
    </svg>
    """
  end

  defp results(assigns) do
    finishers = Enum.filter(assigns.results, & &1.ranking)
    last_rank = if length(finishers) > 1, do: finishers |> Enum.map(& &1.ranking) |> Enum.max()
    mine = Enum.find(assigns.results, &(&1.id == assigns.me.id))

    assigns =
      assign(assigns, last_rank: last_rank, mine: mine, rows: assigns.results ++ assigns.dnf)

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
          ▸ PLAY AGAIN
        </.button>
        <div :if={!@host?} class="blink text-center font-silk text-sm text-blush">
          WAITING FOR THE HOST
        </div>
      </aside>
    </div>
    """
  end
end
