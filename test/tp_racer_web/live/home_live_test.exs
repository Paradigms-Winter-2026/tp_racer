defmodule TpRacerWeb.HomeLiveTest do
  use TpRacerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import TpRacer.AccountsFixtures

  test "guests can create or join a room", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#create-room")
    assert has_element?(view, "#join-form")
  end

  test "shows the logged-in player's name", %{conn: conn} do
    user = user_fixture()
    {:ok, view, _html} = conn |> log_in_user(user) |> live(~p"/")

    assert has_element?(view, "#player-name", user.username)
  end

  test "joining a room goes to its page", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert {:error, {:live_redirect, %{to: "/rooms/ABC123"}}} =
             view |> form("#join-form", join: %{code: " abc123 "}) |> render_submit()
  end
end
