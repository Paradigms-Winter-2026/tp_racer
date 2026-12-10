defmodule TpRacerWeb.RoomLiveTest do
  # Not async: rooms are shared processes that save finished rounds to the DB
  use TpRacerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import TpRacer.AccountsFixtures

  alias TpRacer.Games.{Player, Room, RoomSupervisor}
  alias TpRacerWeb.RoomComponents

  setup %{conn: conn} do
    user = user_fixture()
    player = Player.from_user(user)
    %{conn: log_in_user(conn, user), user: user, player: player}
  end

  # A room hosted by `player`, with no countdown so races start right away
  defp open_room(player, opts \\ [countdown_ms: 0]) do
    {:ok, code} = RoomSupervisor.open_room(player.id, opts)
    code
  end

  # Waits until the room has handled everything sent to it so far
  defp sync(code) do
    [{pid, _}] = Registry.lookup(TpRacer.Games.RoomRegistry, code)
    _ = :sys.get_state(pid)
  end

  test "an unknown room sends you home", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/", flash: %{"error" => "Room not found."}}}} =
             live(conn, ~p"/rooms/ZZZZZZ")
  end

  test "opening the room page joins it and stays joined", %{conn: conn, player: player} do
    code = open_room(player)
    {:ok, view, _html} = live(conn, ~p"/rooms/#{code}")

    assert has_element?(view, "#room-code", code)
    assert has_element?(view, "#player-#{RoomComponents.dom_id(player.id)}")
    assert has_element?(view, "#start-race")
    assert [%{id: id}] = Room.snapshot(code).players
    assert id == player.id
  end

  test "other players show up and aren't the host", %{conn: conn, player: player} do
    code = open_room(player)
    {:ok, view, _html} = live(conn, ~p"/rooms/#{code}")

    other = Player.guest("other", "bread")
    friend = spawn(fn -> Process.sleep(:infinity) end)
    {:ok, _} = Room.join(code, other, friend)
    sync(code)

    assert has_element?(view, "#player-guest-other", "bread")
    assert has_element?(view, "#start-race")
  end

  test "someone who isn't the host can't start", %{conn: conn, player: player} do
    code = open_room(Player.guest("host", "host"))
    host = spawn(fn -> Process.sleep(:infinity) end)
    {:ok, _} = Room.join(code, Player.guest("host", "host"), host)

    {:ok, view, _html} = live(conn, ~p"/rooms/#{code}")

    assert has_element?(view, "#player-#{RoomComponents.dom_id(player.id)}")
    refute has_element?(view, "#start-race")
  end

  test "the host can change the word count", %{conn: conn, player: player} do
    code = open_room(player)
    {:ok, view, _html} = live(conn, ~p"/rooms/#{code}")

    view |> element("#word-count-10") |> render_click()
    sync(code)

    assert Room.snapshot(code).word_count == 10
    assert has_element?(view, "#word-count-10[aria-pressed=true]")
  end

  test "starting shows the countdown", %{conn: conn, player: player} do
    code = open_room(player, countdown_ms: 60_000)
    {:ok, view, _html} = live(conn, ~p"/rooms/#{code}")

    view |> element("#start-race") |> render_click()

    assert has_element?(view, "#countdown")
    assert has_element?(view, "#type-box-locked")
  end

  test "typing every word finishes the race and shows results", %{conn: conn, player: player} do
    code = open_room(player)
    {:ok, view, _html} = live(conn, ~p"/rooms/#{code}")

    view |> element("#word-count-10") |> render_click()
    view |> element("#start-race") |> render_click()
    sync(code)
    _ = render(view)

    assert has_element?(view, "#type-box")
    words = Room.snapshot(code).words

    for {word, i} <- Enum.with_index(words) do
      value = if i == length(words) - 1, do: word, else: word <> " "
      view |> element("#type-box") |> render_hook("type", %{"value" => value})
    end

    sync(code)

    assert has_element?(view, "#results")
    assert has_element?(view, "#my-place", "1ST PLACE")
    assert has_element?(view, "#play-again")
  end

  test "leaving the page leaves the room", %{conn: conn, player: player} do
    code = open_room(player)
    {:ok, view, _html} = live(conn, ~p"/rooms/#{code}")
    assert [_] = Room.snapshot(code).players

    # The test is linked to the LiveView, so don't go down with it
    Process.flag(:trap_exit, true)
    ref = Process.monitor(view.pid)
    Process.exit(view.pid, :kill)
    assert_receive {:DOWN, ^ref, :process, _, _}
    sync(code)

    assert Room.snapshot(code).players == []
  end
end
