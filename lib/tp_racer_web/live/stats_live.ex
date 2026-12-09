defmodule TpRacerWeb.StatsLive do
  use TpRacerWeb, :live_view
  import TpRacerWeb.StatsComponents

  alias TpRacer.Games.PlayerStats

  # Raises Ecto.NoResultsError (rendered as a 404) if there is no such user.
  def mount(%{"username" => username}, _session, socket) do
    stats = PlayerStats.get_by_username!(username)

    socket =
      socket
      |> assign(stats)
      |> assign(:filter, "all")
      |> assign(:filtered_games, stats.games)

    {:ok, socket}
  end

  def handle_event("filter", %{"completed" => filter}, socket) do
    {:noreply,
     socket
     |> assign(:filter, filter)
     |> assign(:filtered_games, filter_games(socket.assigns.games, filter))}
  end

  # A game that was not completed has no wpm (see `PlayerStats`).
  defp filter_games(games, "completed"), do: Enum.reject(games, &incomplete?/1)
  defp filter_games(games, "incomplete"), do: Enum.filter(games, &incomplete?/1)
  defp filter_games(games, _all), do: games

  defp incomplete?(game), do: is_nil(game.wpm)
end
