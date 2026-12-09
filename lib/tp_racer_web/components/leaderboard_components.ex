defmodule TpRacerWeb.LeaderboardComponents do
  use Phoenix.Component
  use Gettext, backend: TpRacerWeb.Gettext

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
      class={[
        "rounded-lg px-4 py-2 text-sm font-semibold transition-colors",
        if(@active,
          do: "bg-slate-200 text-slate-900",
          else: "text-slate-400 hover:bg-slate-800 hover:text-slate-200"
        )
      ]}
    >
      {@label}
    </button>
    """
  end

  @doc """
    Column labels for the leaderboard table.
  """
  def leaderboard_header(assigns) do
    ~H"""
    <tr class="text-left text-sm uppercase tracking-wide text-slate-400">
      <th class="px-4 py-2">rank</th>
      <th class="px-4 py-2">username</th>
      <th class="px-4 py-2">avg wpm</th>
      <th class="px-4 py-2">avg accuracy</th>
      <th class="px-4 py-2">games won</th>
    </tr>
    """
  end

  @doc """
    Row for a single player. `rank` is the player's 1-based position in the list.
    The top three get a gold, silver or bronze ring around their rank number.
  """
  attr :rank, :integer, required: true
  attr :username, :string, required: true
  attr :avg_wpm, :float, required: true
  attr :avg_accuracy, :float, required: true
  attr :wins, :integer, required: true

  def row(assigns) do
    # Backgrounds go on the cells rather than the <tr>, because table rows
    # can't have rounded corners.
    assigns =
      assign(assigns,
        cell: [
          "px-4 py-2 transition-colors group-hover:bg-slate-700",
          rem(assigns.rank, 2) == 0 && "bg-slate-800"
        ]
      )

    ~H"""
    <tr id={"rank-#{@rank}"} class="group text-lg">
      <td class={[@cell, "rounded-l-lg"]}>
        <span class={[
          "inline-flex size-9 items-center justify-center rounded-full border-2 font-bold",
          medal_border(@rank)
        ]}>
          {@rank}
        </span>
      </td>
      <td class={@cell}>
        <%!-- TODO: switch to ~p"/stats/#{@username}" once that route exists --%>
        <.link
          navigate={"/stats/#{@username}"}
          class="underline-offset-4 transition-colors hover:text-sky-300 hover:underline"
        >
          {@username}
        </.link>
      </td>
      <td class={@cell}>{one_decimal(@avg_wpm)}</td>
      <td class={@cell}>{one_decimal(@avg_accuracy)}%</td>
      <td class={[@cell, "rounded-r-lg"]}>{@wins}</td>
    </tr>
    """
  end

  defp medal_border(1), do: "border-yellow-400"
  defp medal_border(2), do: "border-slate-300"
  defp medal_border(3), do: "border-amber-700"
  defp medal_border(_), do: "border-transparent"

  defp one_decimal(number), do: :erlang.float_to_binary(number / 1, decimals: 1)

  @doc """
    A leaderboard table. `entries` must already be sorted, best first.
    Each entry is a map with `username`, `avg_wpm`, `avg_accuracy` and `wins`.
  """
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :entries, :list, required: true

  def leaderboard(assigns) do
    ~H"""
    <div id={@id} class="flex flex-col">
      <p class="text-xl my-2">{@title}</p>
      <table class="w-full border-separate border-spacing-y-1">
        <.leaderboard_header />
        <%= for {entry, i} <- Enum.with_index(@entries, 1) do %>
          <.row rank={i} {entry} />
        <% end %>
      </table>
      <p :if={@entries == []} id={"#{@id}-empty"} class="px-4 py-8 text-center text-slate-400">
        No finished games yet. Play a game to get on the board!
      </p>
    </div>
    """
  end
end
