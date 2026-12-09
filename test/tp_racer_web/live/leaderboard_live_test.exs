defmodule TpRacerWeb.LeaderboardLiveTest do
  use TpRacerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import TpRacer.AccountsFixtures
  import TpRacer.LeaderboardFixtures

  test "shows an empty state when nobody has finished a game", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/leaderboard")

    assert has_element?(view, "#wpm-leaderboard-empty")
    refute has_element?(view, "#rank-1")
  end

  describe "with games played" do
    setup do
      # 250 characters each game. fast: 60 WPM, 100% accuracy, 0 wins.
      # accurate: 50 WPM, ~96% accuracy, 1 win.
      fast = user_fixture(%{username: "fast"})
      accurate = user_fixture(%{username: "accurate"})

      game_with_players_fixture([
        {fast, %{play_ms: 50_000, characters_typed: 250, ranking: 1}},
        {accurate, %{play_ms: 70_000, characters_typed: 260, ranking: 2}}
      ])

      game_with_players_fixture([
        {fast, %{play_ms: 50_000, characters_typed: 250, ranking: 2}},
        {accurate, %{play_ms: 50_000, characters_typed: 260, ranking: 1}}
      ])

      game_with_players_fixture([
        {fast, %{play_ms: 50_000, characters_typed: 250, ranking: 2}},
        {accurate, %{play_ms: 60_000, characters_typed: 260, ranking: 1}}
      ])

      :ok
    end

    test "shows the wpm board by default", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/leaderboard")

      assert has_element?(view, "#wpm-leaderboard")
      refute has_element?(view, "#accuracy-leaderboard")
      assert has_element?(view, "#rank-1", "fast")
    end

    test "usernames link to the player's stats page", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/leaderboard")

      assert has_element?(view, ~s|#rank-1 a[href="/stats/fast"]|)
    end

    test "tabs switch between boards and re-rank players", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/leaderboard")

      view |> element("#wins-tab") |> render_click()
      assert has_element?(view, "#wins-leaderboard")
      assert has_element?(view, "#rank-1", "accurate")

      view |> element("#accuracy-tab") |> render_click()
      assert has_element?(view, "#accuracy-leaderboard")
      assert has_element?(view, "#rank-1", "fast")
    end
  end
end
