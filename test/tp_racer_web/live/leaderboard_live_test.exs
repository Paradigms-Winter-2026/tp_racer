defmodule TpRacerWeb.LeaderboardLiveTest do
  use TpRacerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  test "shows the wpm board by default", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/leaderboard")

    assert has_element?(view, "#wpm-leaderboard")
    refute has_element?(view, "#accuracy-leaderboard")
  end

  test "tabs switch between boards and re-rank players", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/leaderboard")

    view |> element("#accuracy-tab") |> render_click()
    assert has_element?(view, "#accuracy-leaderboard")
    assert has_element?(view, "#rank-1", "homerow")

    view |> element("#wins-tab") |> render_click()
    assert has_element?(view, "#wins-leaderboard")
    assert has_element?(view, "#rank-1", "speedy")
  end
end
