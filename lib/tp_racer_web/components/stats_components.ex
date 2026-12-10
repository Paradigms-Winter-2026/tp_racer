defmodule TpRacerWeb.StatsComponents do
  use Phoenix.Component
  use Gettext, backend: TpRacerWeb.Gettext

  import TpRacerWeb.ArcadeComponents

  @doc """
    Username, displayed above the overall stat cards
  """
  attr :user_name, :string, required: true

  def user_info(assigns) do
    ~H"""
    <div class="flex flex-col gap-2">
      <.label_text>Player stats</.label_text>
      <.header_title class="text-[44px] uppercase">{@user_name}</.header_title>
    </div>
    """
  end

  @doc """
    Basic stat card component.
  """
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :color, :string, default: "mint"

  def stat_card(assigns) do
    ~H"""
    <.stat_tile label={@label} value={@value} color={@color} class="min-w-[200px] flex-1" />
    """
  end

  @doc """
    Row for a single game
  """
  attr :wpm, :float, default: nil
  attr :raw, :float, default: nil
  attr :accuracy, :float, default: nil

  attr :dt, :map,
    default: nil,
    doc: "`%{date: ..., time: ...}`, or `nil` if the race never started"

  attr :index, :integer, required: true

  def game_info(assigns) do
    ~H"""
    <tr>
      <td class="text-mint">
        <.chip :if={is_nil(@wpm)} color="blush" class="text-[13px]">DNF</.chip>
        {if @wpm, do: format_stat(@wpm)}
      </td>
      <td class={is_nil(@raw) && "text-mute"}>{format_stat(@raw)}</td>
      <td class={is_nil(@accuracy) && "text-mute"}>{format_stat(@accuracy, "%")}</td>
      <td>
        <span :if={@dt}>{@dt.date} <span class="text-mute">{@dt.time}</span></span>
        <span :if={!@dt} class="text-mute">—</span>
      </td>
    </tr>
    """
  end

  # Rounded to 1 decimal for display. `nil` (game not completed) shows as a dash.
  defp format_stat(value, suffix \\ "")
  defp format_stat(nil, _suffix), do: "—"

  defp format_stat(value, suffix),
    do: :erlang.float_to_binary(value, decimals: 1) <> suffix

  @doc """
    A table of games, with all / completed / incomplete filter chips.
    Sends `"filter"` with `%{"completed" => filter}` when a chip is picked.
  """
  attr :filtered_games, :list, required: true
  attr :filter, :string, default: "all"

  def games(assigns) do
    ~H"""
    <.panel aria-label="Games" class="flex flex-col gap-3.5 px-6 py-5">
      <div class="flex flex-wrap items-center justify-between gap-3">
        <h2 class="m-0 font-pixel text-base font-normal">GAMES</h2>
        <form
          id="games-filter"
          phx-change="filter"
          class="flex gap-2 font-silk text-sm"
          aria-label="Filter games"
        >
          <label
            :for={
              {value, label} <- [
                {"all", "ALL"},
                {"completed", "COMPLETED"},
                {"incomplete", "INCOMPLETE"}
              ]
            }
            class={[
              "cham-s px-btn px-4 py-2.5 has-[:focus-visible]:shadow-[inset_0_0_0_3px_var(--color-butter)]",
              if(@filter == value, do: "bg-mint text-ink", else: "bg-panel text-cream")
            ]}
          >
            <input
              type="radio"
              name="completed"
              value={value}
              checked={@filter == value}
              class="sr-only"
            />
            {label}
          </label>
        </form>
      </div>
      <table class="arcade-table">
        <thead>
          <tr>
            <th scope="col" class="w-[20%]">WPM</th>
            <th scope="col" class="w-[20%]">RAW</th>
            <th scope="col" class="w-[22%]">ACCURACY</th>
            <th scope="col">DATE</th>
          </tr>
        </thead>
        <tbody>
          <.game_info :for={{game, index} <- Enum.with_index(@filtered_games)} {game} index={index} />
        </tbody>
      </table>
      <p :if={@filtered_games == []} class="m-0 py-6 text-center text-mute">No games here yet.</p>
    </.panel>
    """
  end
end
