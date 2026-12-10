defmodule TpRacerWeb.RoomComponents do
  @moduledoc """
  Pieces of the room screens: lobby player cards, the race lanes (each
  player is a roll with their remaining words on sheets running left) and
  the results rows.

  Players are plain maps. The keys used here:

    * `:id`, `:name`, `:color` (hex string)
    * `:host?`, `:guest?` (lobby badges)
    * `:idx` - how many words they've finished
    * `:wpm`, `:accuracy`, `:time` - display strings/numbers
    * `:ranking` - finishing place, `nil` if not finished (yet)
  """
  use Phoenix.Component

  import TpRacerWeb.ArcadeComponents

  use Phoenix.VerifiedRoutes,
    endpoint: TpRacerWeb.Endpoint,
    router: TpRacerWeb.Router,
    statics: TpRacerWeb.static_paths()

  @doc ~S"""
  A DOM-safe version of a player id (`"guest:abc"` becomes `"guest-abc"`),
  so it works in CSS selectors.
  """
  def dom_id(id), do: String.replace(id, ~r/[^A-Za-z0-9_-]/, "-")

  @doc "A player's card in the waiting room."
  attr :player, :map, required: true
  attr :me?, :boolean, default: false

  def player_card(assigns) do
    ~H"""
    <li
      id={"player-#{dom_id(@player.id)}"}
      class={[
        "box-border flex flex-col items-center gap-2 rounded-[14px] px-3.5 pt-6 pb-3.5",
        if(@me?,
          do: "bg-mint/8 shadow-[inset_0_0_0_3px_rgba(143,233,225,.35)]",
          else: "bg-white/3"
        )
      ]}
    >
      <.roll scale={3} class={@me? && "bob"} />
      <div class="max-w-full truncate font-silk text-[15px]" style={"color: #{@player.color}"}>
        {@player.name}
      </div>
      <div class="flex h-[22px] gap-1.5">
        <.chip :if={@player.host?} color="butter">HOST</.chip>
        <.chip :if={@player.guest?}>GUEST</.chip>
        <.chip :if={@me?} color="mint">YOU</.chip>
      </div>
    </li>
    """
  end

  @doc "An empty waiting room slot."
  def open_slot(assigns) do
    ~H"""
    <li class="box-border flex min-h-[187px] items-center justify-center rounded-[14px] border-[3px] border-dashed border-rule font-silk text-sm text-[#8F86B8]">
      OPEN
    </li>
    """
  end

  @doc """
  One lane of the race: the player's name, their remaining words on sheets,
  and their roll on the right. `me?` draws the bigger lane with the word
  being typed (coloured letter by letter from `input`).
  """
  attr :player, :map, required: true
  attr :words, :list, required: true
  attr :me?, :boolean, default: false
  attr :input, :string, default: ""

  def lane(assigns) do
    # Everything is a multiple of the pixel scale so the sheets line up
    # with the roll sprite (its sheet is 18 sprite pixels tall).
    s = if assigns.me?, do: 5, else: 3
    {roll_w, roll_h} = sprite_size(:roll_race, s)
    idx = assigns.player.idx

    sheets =
      for {word, i} <- Enum.with_index(assigns.words), i >= idx - 1 do
        %{
          i: i,
          word: word,
          width: sheet_width(word, assigns.me?),
          torn?: i < idx,
          current?: i == idx,
          bg: if(assigns.me? and i == idx, do: "#FFFDF7", else: "#F4EBD8")
        }
      end

    assigns =
      assign(assigns,
        s: s,
        roll_w: roll_w,
        roll_h: roll_h,
        sheets: sheets,
        letters:
          if(assigns.me?, do: letters(Enum.at(assigns.words, idx), assigns.input), else: [])
      )

    ~H"""
    <%!-- The race roll has its sheet erased so the sheets above can slide
         under it. Once a lane is done there are none left, so it switches to
         the full roll with its own sheet. --%>
    <div
      id={"lane-#{dom_id(@player.id)}"}
      class={[
        "flex items-end gap-4 rounded-[14px] px-5",
        @me? && "bg-mint/7 py-2.5"
      ]}
    >
      <div class="flex w-[140px] shrink-0 flex-col gap-1 self-center font-silk">
        <div class="truncate text-lg" style={"color: #{@player.color}"}>{@player.name}</div>
        <div class="text-sm text-mute">{lane_status(@player)}</div>
      </div>

      <%!-- Sheets hug the roll when they fit. When they don't, `safe` pins
           them to the left so the word being typed stays in view and the rest
           run under the roll. The negative margin and matching padding give
           the torn sheet room to fly off to the left without being clipped. --%>
      <div
        class="flex min-w-0 flex-1 [justify-content:safe_flex-end] [overflow-x:clip]"
        style={"margin-left: -156px; padding-left: 156px; margin-right: -#{18 * @s + 16}px"}
      >
        <div
          :for={sheet <- @sheets}
          :key={sheet.i}
          class={[
            "relative box-border flex shrink-0 items-center justify-center border-y-ink text-lead",
            sheet.torn? && "torn"
          ]}
          style={"width: #{sheet.width}px; height: #{18 * @s}px; background: #{sheet.bg}; border-top-width: #{@s}px; border-bottom-width: #{@s}px; border-style: solid none; font-size: #{if @me?, do: 30, else: 20}px#{torn_offset(sheet)}"}
        >
          <div
            :if={!sheet.torn?}
            class="absolute inset-y-0 right-0"
            style={"width: #{@s}px; background: repeating-linear-gradient(180deg, #E2CFAF 0 #{@s}px, transparent #{@s}px #{2 * @s}px)"}
          >
          </div>
          <.torn_edge :if={sheet.i <= @player.idx} side="left" scale={@s} fill={sheet.bg} />
          <.torn_edge :if={sheet.torn?} side="right" scale={@s} fill={sheet.bg} />
          <%= if @me? and sheet.current? do %>
            <span class="flex" aria-hidden="true">
              <span :for={l <- @letters} style={"color: #{l.color}; text-decoration: #{l.deco}"}>
                {l.ch}
              </span>
              <span class="caret text-typo">_</span>
            </span>
            <span class="sr-only">{sheet.word}</span>
          <% else %>
            {sheet.word}
          <% end %>
        </div>
      </div>

      <div class="relative z-[2] shrink-0" style={"width: #{@roll_w}px; height: #{@roll_h}px"}>
        <img
          src={
            if @player.idx >= length(@words),
              do: ~p"/images/tp/roll-race-done.png",
              else: ~p"/images/tp/roll-race.png"
          }
          alt=""
          width={@roll_w}
          height={@roll_h}
          class="px block"
        />
        <span
          :if={@player.ranking}
          class="cham-s absolute top-[66%] left-[60%] -translate-1/2 bg-butter px-2 py-1.5 font-pixel text-[11px] whitespace-nowrap text-ink"
        >
          {ordinal(@player.ranking)}
        </span>
      </div>
    </div>
    """
  end

  # A torn sheet takes up no room, so the strip doesn't shift while it falls;
  # it sits just left of the current sheet.
  defp torn_offset(%{torn?: true, width: w}),
    do: "; position: relative; left: -#{w}px; margin-right: -#{w}px"

  defp torn_offset(_sheet), do: ""

  defp lane_status(%{ranking: rank}) when is_integer(rank), do: "#{ordinal(rank)} PLACE"
  defp lane_status(%{wpm: wpm}), do: "#{wpm} WPM"

  defp sheet_width(word, true), do: max(70, String.length(word) * 15 + 30)
  defp sheet_width(word, false), do: max(42, String.length(word) * 10 + 18)

  # The word being typed, letter by letter: dark when right, red and
  # underlined when wrong, grey when not typed yet. Extra letters past the
  # end of the word are red and struck through.
  defp letters(nil, _input), do: []

  defp letters(word, input) do
    word_chars = String.graphemes(word)
    typed = String.graphemes(input)

    in_word =
      word_chars
      |> Enum.with_index()
      |> Enum.map(fn {ch, i} ->
        case Enum.at(typed, i) do
          nil -> %{ch: ch, color: "#8C8499", deco: "none"}
          ^ch -> %{ch: ch, color: "#1E1A33", deco: "none"}
          _ -> %{ch: ch, color: "#C23B6B", deco: "underline"}
        end
      end)

    extra =
      typed
      |> Enum.drop(length(word_chars))
      |> Enum.map(&%{ch: &1, color: "#C23B6B", deco: "line-through"})

    in_word ++ extra
  end

  @doc """
  A row in the results list. The podium gets a toilet roll; last place
  and anyone who didn't finish get a poop.
  """
  attr :player, :map, required: true
  attr :me?, :boolean, default: false
  attr :last?, :boolean, default: false

  def result_row(assigns) do
    ~H"""
    <li
      id={"result-#{dom_id(@player.id)}"}
      class={[
        "grid h-[92px] grid-cols-[64px_96px_1fr_110px_90px_80px] items-center gap-4 rounded-[14px] px-4",
        if(@me?,
          do: "bg-mint/8 shadow-[inset_0_0_0_3px_rgba(143,233,225,.35)]",
          else: "bg-white/3"
        ),
        is_nil(@player.ranking) && "opacity-60"
      ]}
    >
      <.place_badge rank={@player.ranking} class="justify-self-start" />
      <span class="flex h-20 items-center justify-center">
        <.result_sprite player={@player} last?={@last?} class={@me? && "bob"} />
      </span>
      <span class="flex min-w-0 items-center gap-2.5 font-silk text-lg">
        <span class="truncate" style={"color: #{@player.color}"}>{@player.name}</span>
        <.chip :if={@me?} color="mint">YOU</.chip>
      </span>
      <span class="text-right text-[34px]">{@player.wpm || "—"}</span>
      <span class="text-right text-[28px] text-mute">{@player.accuracy || "—"}</span>
      <span class="text-right text-[28px] text-mute">{@player.time || "DNF"}</span>
    </li>
    """
  end

  @doc "The roll (podium) or poop (last / didn't finish) for a result."
  attr :player, :map, required: true
  attr :last?, :boolean, default: false
  attr :big, :boolean, default: false
  attr :class, :any, default: nil

  def result_sprite(assigns) do
    ~H"""
    <%= cond do %>
      <% is_nil(@player.ranking) -> %>
        <.poop dnf scale={if @big, do: 8, else: 4} class={@class} />
      <% @last? -> %>
        <.poop scale={if @big, do: 8, else: 4} class={@class} />
      <% true -> %>
        <.roll scale={if @big, do: 4, else: 2} class={@class} />
    <% end %>
    """
  end
end
