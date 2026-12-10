defmodule TpRacerWeb.RoomLiveTest do
  use TpRacerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  test "opens in the lobby", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/rooms/K7PQ2M")

    assert has_element?(view, "#room-code", "K7PQ2M")
    assert has_element?(view, "#players")
    assert has_element?(view, "#start-race")
  end

  test "starting the race shows the countdown", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/rooms/K7PQ2M")

    view |> element("#start-race") |> render_click()

    assert has_element?(view, "#countdown")
    assert has_element?(view, "#type-box-locked")
  end

  test "the race screen has a type box", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/rooms/K7PQ2M?view=race")

    assert has_element?(view, "#type-box")
  end

  test "the results screen shows places", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/rooms/K7PQ2M?view=results")

    assert has_element?(view, "#results")
    assert has_element?(view, "#my-place")
    assert has_element?(view, "#play-again")
  end
end
