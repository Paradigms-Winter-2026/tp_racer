defmodule TpRacerWeb.StatsLive do
  use TpRacerWeb, :live_view
  import TpRacerWeb.StatsComponents

  alias TpRacer.{Accounts, Games}
  alias TpRacer.Accounts.Scope

  # Shows the stats of the user named in the URL, who isn't necessarily the
  # viewer. Raises Ecto.NoResultsError (rendered as a 404) if there is no such user.
  def mount(%{"username" => username}, _session, socket) do
    user = Accounts.get_user_by_username!(username)
    stats = Games.user_stats(player_scope(user))

    socket =
      socket
      |> assign(:player, user)
      |> assign(:user_name, user.username)
      |> assign(:page_title, "#{user.username} stats")
      |> assign(:active, own_page(socket.assigns.current_scope, user))
      |> assign(:tests_started, stats.tests_started)
      |> assign(:tests_completed, stats.tests_completed)
      |> assign(:time_typing, format_duration(stats.time_typing_ms))
      |> assign_games("all")

    {:ok, socket}
  end

  def handle_event("filter", %{"completed" => filter}, socket) do
    {:noreply, assign_games(socket, filter)}
  end

  defp assign_games(socket, filter) do
    games =
      socket.assigns.player
      |> player_scope()
      |> Games.list_games(filter)
      |> Enum.map(&game_row/1)

    assign(socket, filter: filter, filtered_games: games)
  end

  # Highlight the nav link only when you're looking at your own stats
  defp own_page(%{user: %{id: id}}, %{id: id}), do: :stats
  defp own_page(_scope, _user), do: nil

  # The Games stats functions only read `scope.user`. This scope is for the
  # player whose stats are shown, not the viewer (that's `@current_scope`).
  defp player_scope(user), do: Scope.for_user(user)

  defp game_row(game) do
    %{
      wpm: game.wpm,
      raw: game.raw_wpm,
      accuracy: game.accuracy,
      dt: datetime(game.start_time)
    }
  end

  # A game's start_time is nil until its race starts
  defp datetime(nil), do: nil

  defp datetime(start_time) do
    %{
      date: Calendar.strftime(start_time, "%Y-%m-%d"),
      time: Calendar.strftime(start_time, "%H:%M")
    }
  end

  # HH:MM:SS. Not a `Time`: the total over many games can pass 24 hours.
  defp format_duration(ms) do
    seconds = div(ms, 1000)

    [div(seconds, 3600), rem(div(seconds, 60), 60), rem(seconds, 60)]
    |> Enum.map_join(":", &(&1 |> Integer.to_string() |> String.pad_leading(2, "0")))
  end
end
