defmodule TpRacerWeb.HomeLiveTest do
  use TpRacerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import TpRacer.AccountsFixtures

  alias TpRacer.Games
  alias TpRacer.Games.{Player, Room}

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

  test "a guest is named after their session's guest id", %{conn: conn} do
    conn = Plug.Test.init_test_session(conn, %{"guest_id" => "3f9a1c0be27d4a55"})
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#player-name", "guest-3f9a")
  end

  test "a new visitor gets a guest name", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    assert view |> element("#player-name") |> render() =~ ~r/guest-[0-9a-f]{4}/
  end

  describe "create room" do
    test "as a guest, opens a room and goes to it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert {:error, {:live_redirect, %{to: "/rooms/" <> code}}} =
               view |> element("#create-room") |> render_click()

      assert Room.exists?(code)
    end

    test "when logged in, opens a room hosted by the user", %{conn: conn} do
      user = user_fixture()
      {:ok, view, _html} = conn |> log_in_user(user) |> live(~p"/")

      assert {:error, {:live_redirect, %{to: "/rooms/" <> code}}} =
               view |> element("#create-room") |> render_click()

      assert Room.snapshot(code).host_id == "user:#{user.id}"
    end
  end

  describe "join room" do
    test "goes to an open room's page", %{conn: conn} do
      {:ok, code} = Games.create_room(Player.guest("host", "host"))
      {:ok, view, _html} = live(conn, ~p"/")

      assert {:error, {:live_redirect, %{to: path}}} =
               view
               |> form("#join-form", join: %{code: " #{String.downcase(code)} "})
               |> render_submit()

      assert path == "/rooms/#{code}"
    end

    test "stays put when there's no such room", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      view |> form("#join-form", join: %{code: "ZZZZZZ"}) |> render_submit()

      assert has_element?(view, "#join-form")
      assert render(view) =~ "Room not found."
    end
  end
end
