defmodule TpRacerWeb.LeaderboardLive do
  use TpRacerWeb, :live_view

  import TpRacerWeb.LeaderboardComponents, only: [leaderboard: 1, board_tab: 1]

  alias TpRacer.Games.Leaderboard

  # Each board: key used in events and DOM ids, title shown, and the field
  # passed to `Leaderboard.list_players/1` to sort by.
  @boards [
    %{key: "wpm", title: "highest wpm", sort_by: :avg_wpm},
    %{key: "accuracy", title: "highest accuracy", sort_by: :avg_accuracy},
    %{key: "wins", title: "most wins", sort_by: :wins}
  ]
  @board_keys Enum.map(@boards, & &1.key)

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Leaderboard")
     |> assign(:boards, @boards)
     |> select_board("wpm")}
  end

  @impl true
  def handle_event("select_board", %{"board" => key}, socket) when key in @board_keys do
    {:noreply, select_board(socket, key)}
  end

  defp select_board(socket, key) do
    board = Enum.find(@boards, &(&1.key == key))

    assign(socket, board: board, entries: Leaderboard.list_players(board.sort_by))
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div id="board-tabs" class="mb-4 flex gap-2">
        <.board_tab
          :for={board <- @boards}
          board={board.key}
          label={board.title}
          active={board.key == @board.key}
        />
      </div>
      <.leaderboard
        id={"#{@board.key}-leaderboard"}
        title={@board.title}
        entries={@entries}
      />
    </Layouts.app>
    """
  end
end
