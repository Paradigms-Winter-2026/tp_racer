defmodule TpRacerWeb.LeaderboardLive do
  use TpRacerWeb, :live_view

  import TpRacerWeb.LeaderboardComponents, only: [leaderboard: 1, board_tab: 1]

  alias TpRacer.Games.Leaderboard

  # Each board: key used in events and DOM ids, title shown, and the field
  # passed to `Leaderboard.list_players/1` to sort by.
  @boards [
    %{key: "wpm", title: "Highest WPM", sort_by: :avg_wpm},
    %{key: "accuracy", title: "Accuracy", sort_by: :avg_accuracy},
    %{key: "wins", title: "Most wins", sort_by: :wins}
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
    <Layouts.app flash={@flash} current_scope={@current_scope} active={:leaderboard}>
      <div class="flex flex-col gap-6">
        <div class="flex flex-wrap items-end justify-between gap-6">
          <div class="flex flex-col gap-3">
            <.header_title class="text-[44px]">HIGH SCORES</.header_title>
            <.stars />
          </div>
          <div id="board-tabs" class="flex flex-wrap gap-2.5">
            <.board_tab
              :for={board <- @boards}
              board={board.key}
              label={board.title}
              active={board.key == @board.key}
            />
          </div>
        </div>
        <.leaderboard
          id={"#{@board.key}-leaderboard"}
          title={@board.title}
          entries={@entries}
          stat={@board.sort_by}
          me={@current_scope && @current_scope.user && @current_scope.user.username}
        />
      </div>
    </Layouts.app>
    """
  end
end
