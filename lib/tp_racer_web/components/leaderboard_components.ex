defmodule TpRacerWeb.LeaderboardComponents do
  use Phoenix.Component
  use Gettext, backend: TpRacerWeb.Gettext

  import TpRacerWeb.ArcadeComponents

  @doc """
    Button that switches which leaderboard is shown.
    Sends a `"select_board"` event with the board's key.
  """
  attr :board, :string, required: true
  attr :label, :string, required: true
  attr :active, :boolean, default: false

  def board_tab(assigns) do
    ~H"""
    <button
      id={"#{@board}-tab"}
      type="button"
      phx-click="select_board"
      phx-value-board={@board}
      aria-pressed={to_string(@active)}
      class={[
        "cham-s px-btn border-0 px-[18px] py-3 font-silk text-sm uppercase",
        if(@active, do: "bg-mint text-ink", else: "bg-panel text-cream")
      ]}
    >
      {@label}
    </button>
    """
  end

  @doc """
    The top three on a little podium, each with a toilet roll: 2nd, 1st, 3rd.
    `stat` is the field the board is sorted by.
  """
  attr :entries, :list, required: true
  attr :stat, :atom, required: true

  def podium(assigns) do
    top = Enum.take(assigns.entries, 3)
    # 2nd on the left, 1st in the middle, 3rd on the right
    order = for i <- [1, 0, 2], entry = Enum.at(top, i), do: {entry, i + 1}
    assigns = assign(assigns, order: order)

    ~H"""
    <.panel
      aria-label="Top three"
      class="flex min-w-[320px] flex-1 flex-col gap-4 p-6 lg:max-w-[460px]"
    >
      <h2 class="m-0 font-pixel text-base font-normal">TOP ROLLS</h2>
      <div class="flex flex-1 items-end gap-2.5">
        <div :for={{entry, rank} <- @order} class="flex flex-1 flex-col items-center gap-1.5">
          <.roll scale={if rank == 1, do: 4, else: 3} />
          <div class={["max-w-full truncate font-silk text-sm", podium_color(rank)]}>
            {entry.username}
          </div>
          <div class="text-[26px] leading-none">{format_stat(@stat, Map.fetch!(entry, @stat))}</div>
          <div class={[
            "cham flex w-full justify-center pt-3.5 font-pixel text-lg text-ink",
            podium_block(rank)
          ]}>
            {ordinal(rank)}
          </div>
        </div>
      </div>
    </.panel>
    """
  end

  defp podium_color(1), do: "text-butter"
  defp podium_color(2), do: "text-lilac"
  defp podium_color(3), do: "text-blush"

  defp podium_block(1), do: "h-[180px] bg-butter"
  defp podium_block(2), do: "h-[130px] bg-lilac"
  defp podium_block(3), do: "h-[90px] bg-blush"

  defp format_stat(:avg_wpm, value), do: "#{one_decimal(value)} WPM"
  defp format_stat(:avg_accuracy, value), do: "#{one_decimal(value)}%"
  defp format_stat(:wins, value), do: "#{value} WINS"

  @doc """
    Column labels for the leaderboard table.
  """
  def leaderboard_header(assigns) do
    ~H"""
    <tr>
      <th scope="col" class="w-[14%]">RANK</th>
      <th scope="col" class="w-[34%]">PLAYER</th>
      <th scope="col" class="w-[18%]">AVG WPM</th>
      <th scope="col" class="w-[18%]">AVG ACC</th>
      <th scope="col" class="w-[16%]">WINS</th>
    </tr>
    """
  end

  @doc """
    Row for a single player. `rank` is the player's 1-based position in the list.
    The top three get a butter, lilac or pink badge; `me?` highlights your row.
  """
  attr :rank, :integer, required: true
  attr :username, :string, required: true
  attr :avg_wpm, :float, required: true
  attr :avg_accuracy, :float, required: true
  attr :wins, :integer, required: true
  attr :me?, :boolean, default: false
  attr :rest, :global

  def row(assigns) do
    ~H"""
    <tr id={"rank-#{@rank}"} class={@me? && "[&>*]:bg-mint/8"}>
      <td>
        <span
          :if={@rank <= 3}
          class={[
            "cham-s inline-block min-w-10 px-2 py-2 text-center font-pixel text-[13px] text-ink",
            medal(@rank)
          ]}
        >
          {@rank}
        </span>
        <span
          :if={@rank > 3}
          class="inline-block min-w-10 text-center font-pixel text-[13px] text-mute"
        >
          {@rank}
        </span>
      </td>
      <td class="uppercase">
        {@username}
        <span :if={@me?} class="font-silk text-xs text-mute">YOU</span>
      </td>
      <td class="text-mint">{one_decimal(@avg_wpm)}</td>
      <td>{one_decimal(@avg_accuracy)}%</td>
      <td>{@wins}</td>
    </tr>
    """
  end

  defp medal(1), do: "bg-butter"
  defp medal(2), do: "bg-lilac"
  defp medal(3), do: "bg-blush"

  defp one_decimal(number), do: :erlang.float_to_binary(number / 1, decimals: 1)

  @doc """
    A leaderboard: the podium and the full table. `entries` must already be
    sorted, best first. Each entry is a map with `username`, `avg_wpm`,
    `avg_accuracy` and `wins`.
  """
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :entries, :list, required: true
  attr :stat, :atom, default: :avg_wpm, doc: "the field the board is sorted by"
  attr :me, :string, default: nil, doc: "the viewer's username, to highlight their row"

  def leaderboard(assigns) do
    ~H"""
    <div id={@id} class="flex flex-1 flex-wrap gap-6">
      <.podium :if={@entries != []} entries={@entries} stat={@stat} />
      <.panel aria-label={@title} class="min-w-[320px] flex-[2] px-6 py-5">
        <table class="arcade-table">
          <thead><.leaderboard_header /></thead>
          <tbody>
            <.row
              :for={{entry, i} <- Enum.with_index(@entries, 1)}
              rank={i}
              username={entry.username}
              avg_wpm={entry.avg_wpm}
              avg_accuracy={entry.avg_accuracy}
              wins={entry.wins}
              me?={entry.username == @me}
            />
          </tbody>
        </table>
        <p :if={@entries == []} id={"#{@id}-empty"} class="m-0 px-4 py-8 text-center text-mute">
          No finished games yet. Play a game to get on the board!
        </p>
      </.panel>
    </div>
    """
  end
end
