defmodule TpRacerWeb.StatsLiveTest do
  use TpRacerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import TpRacer.AccountsFixtures
  import TpRacer.GamesFixtures

  alias TpRacer.Accounts.Scope

  setup do
    user = user_fixture()
    %{user: user, scope: Scope.for_user(user)}
  end

  test "shows the user's totals and games", %{conn: conn, user: user, scope: scope} do
    # 150 correct characters in 30 s is 60 WPM; 160 typed (10 wrong) is
    # 64 raw WPM and 93.8% accuracy
    finished_game_fixture(scope, %{character_count: 150}, %{
      play_ms: 30_000,
      characters_typed: 160,
      errors: 10
    })

    {:ok, _lv, html} = live(conn, ~p"/stats/#{user.username}")

    assert html =~ user.username
    assert html =~ "00:00:30"
    assert html =~ "60.0"
    assert html =~ "64.0"
    assert html =~ "93.8%"
  end

  test "shows a game whose race never started", %{conn: conn, user: user, scope: scope} do
    game_fixture(scope)

    assert {:ok, _lv, html} = live(conn, ~p"/stats/#{user.username}")
    assert html =~ user.username
  end

  test "filters completed and incomplete games", %{conn: conn, user: user, scope: scope} do
    finished_game_fixture(scope, %{character_count: 150}, %{
      play_ms: 30_000,
      characters_typed: 160,
      errors: 10
    })

    started_game_fixture(scope)

    {:ok, lv, _html} = live(conn, ~p"/stats/#{user.username}")

    html =
      lv |> element("form[phx-change=filter]") |> render_change(%{"completed" => "incomplete"})

    refute html =~ "60.0"

    html =
      lv |> element("form[phx-change=filter]") |> render_change(%{"completed" => "completed"})

    assert html =~ "60.0"
  end

  test "ignores the username's case", %{conn: conn, user: user} do
    assert {:ok, _lv, _html} = live(conn, "/stats/#{String.upcase(user.username)}")
  end

  test "is a 404 for an unknown username", %{conn: conn} do
    assert_error_sent 404, fn -> get(conn, ~p"/stats/nobody_here") end
  end
end
