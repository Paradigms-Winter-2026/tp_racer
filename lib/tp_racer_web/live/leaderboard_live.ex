defmodule TpRacerWeb.LeaderboardLive do
  use TpRacerWeb, :live_view

  import TpRacerWeb.LeaderboardComponents, only: [leaderboard: 1, board_tab: 1]

  # Each board: key used in events and DOM ids, title shown, field it is sorted by.
  @boards [
    %{key: "wpm", title: "highest wpm", sort_by: :avg_wpm},
    %{key: "accuracy", title: "highest accuracy", sort_by: :avg_accuracy},
    %{key: "wins", title: "most wins", sort_by: :wins}
  ]
  @board_keys Enum.map(@boards, & &1.key)

  @impl true
  def mount(_params, _session, socket) do
    # TODO: replace with real data from the database once the query exists.
    entries = [
      %{username: "speedy", avg_wpm: 142.3, avg_accuracy: 98.1, wins: 31},
      %{username: "keyclacker", avg_wpm: 128.7, avg_accuracy: 96.4, wins: 22},
      %{username: "homerow", avg_wpm: 115.0, avg_accuracy: 99.2, wins: 17},
      %{username: "typo_king", avg_wpm: 101.9, avg_accuracy: 88.5, wins: 9},
      %{username: "slowpoke", avg_wpm: 54.2, avg_accuracy: 94.0, wins: 2}
    ]

    {:ok,
     socket
     |> assign(:page_title, "Leaderboard")
     |> assign(:boards, @boards)
     |> assign(:entries, entries)
     |> select_board("wpm")}
  end

  @impl true
  def handle_event("select_board", %{"board" => key}, socket) when key in @board_keys do
    {:noreply, select_board(socket, key)}
  end

  defp select_board(socket, key) do
    board = Enum.find(@boards, &(&1.key == key))
    sorted = Enum.sort_by(socket.assigns.entries, &Map.fetch!(&1, board.sort_by), :desc)

    assign(socket, board: board, sorted_entries: sorted)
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
        entries={@sorted_entries}
      />
    </Layouts.app>
    """
  end
end
