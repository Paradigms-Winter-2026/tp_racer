defmodule TpRacerWeb.StatsLive do
  use TpRacerWeb, :live_view
  import TpRacerWeb.StatsComponents

  def mount(_params, _session, socket) do
    opts = [
      user_name: "sample",
      tests_started: 9999,
      tests_completed: 1,
      time_typing: "12:34:56",
      games: [
        %{
          wpm: 123,
          raw: 123,
          accuracy: 0.1,
          dt: %{date: "2026-11-22", time: "00:00"},
          completed: true
        },
        %{
          wpm: 98,
          raw: 123,
          accuracy: 0.1,
          dt: %{date: "2026-11-22", time: "00:00"},
          completed: true
        },
        %{
          wpm: 1,
          raw: 123,
          accuracy: 0.1,
          dt: %{date: "2026-11-22", time: "00:00"},
          completed: false
        }
      ]
    ]

    socket =
      socket
      |> assign(:filter, "all")

    socket =
      Enum.reduce(
        opts,
        socket,
        fn {key, val}, acc -> assign(acc, key, val) end
      )
      |> assign(:filtered_games, opts[:games])

    {:ok, socket}
  end

  def handle_event("filter", %{"completed" => filter}, socket) do
    {:noreply,
     socket
     |> assign(:filter, filter)
     |> assign(:filtered_games, filter_games(socket.assigns.games, filter))}
  end

  defp filter_games(games, "completed"), do: Enum.filter(games, & &1.completed)
  defp filter_games(games, "incomplete"), do: Enum.reject(games, & &1.completed)
  defp filter_games(games, _all), do: games
end
