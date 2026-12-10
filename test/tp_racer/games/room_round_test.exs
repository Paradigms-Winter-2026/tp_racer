defmodule TpRacer.Games.RoomRoundTest do
  # Not async: the Room process saves rounds itself, so the sandbox runs shared
  use TpRacer.DataCase, async: false

  import TpRacer.AccountsFixtures

  alias TpRacer.Games
  alias TpRacer.Games.{Game, Player, Room, RoomSupervisor}

  setup context do
    host = Player.from_user(user_fixture())
    opts = Keyword.merge([countdown_ms: 0, finish_grace_ms: 5_000], context[:room_opts] || [])
    {:ok, code} = RoomSupervisor.open_room(host.id, opts)
    [{room, _}] = Registry.lookup(TpRacer.Games.RoomRegistry, code)
    on_exit(fn -> DynamicSupervisor.terminate_child(RoomSupervisor, room) end)

    Room.subscribe(code)
    {:ok, _} = Room.join(code, host)

    %{code: code, host: host, room: room}
  end

  describe "a round" do
    test "counts down, races, and is saved once everyone finishes", %{code: code, host: host} do
      other = join_user(code)
      start_racing!(code)

      {:ok, %{status: :racing}} = Room.finish(code, other.id, stats(20_000))
      {:ok, snapshot} = Room.finish(code, host.id, stats(25_000))

      assert snapshot.status == :finished
      [game] = Repo.all(Game)
      # The race start, compared to the second (the column may not keep milliseconds)
      race_start = DateTime.from_unix!(snapshot.started_at, :millisecond)
      assert DateTime.truncate(game.start_time, :second) == DateTime.truncate(race_start, :second)

      assert Enum.map(Games.list_game_players(game), &{&1.user_id, &1.ranking}) ==
               [{other.user_id, 1}, {host.user_id, 2}]
    end

    @tag room_opts: [finish_grace_ms: 50]
    test "ends a while after the first finish, so an idle player can't hold it up",
         %{code: code, host: host} do
      idle = join_user(code)
      start_racing!(code)

      {:ok, %{status: :racing}} = Room.finish(code, host.id, stats(20_000))
      assert_receive {:room_updated, %{status: :finished}}, 1_000

      [game] = Repo.all(Game)
      rows = Map.new(Games.list_game_players(game), &{&1.user_id, &1})
      assert rows[host.user_id].ranking == 1
      assert %{ranking: nil, play_ms: nil} = rows[idle.user_id]

      # The room is usable again
      assert {:ok, %{status: :countdown}} = Room.start_round(code)
    end

    test "a player whose connection drops can rejoin it", %{code: code} do
      other = Player.from_user(user_fixture())
      old_pid = spawn_player()
      {:ok, _} = Room.join(code, other, old_pid)
      start_racing!(code)

      kill(old_pid)
      assert_receive {:room_updated, %{players: [_host]}}

      assert {:ok, %{status: :racing, players: [_, _]}} = Room.join(code, other, spawn_player())
      assert {:ok, _} = Room.finish(code, other.id, stats(20_000))
    end

    test "is still saved when the players who finished leave and then everyone else does",
         %{code: code, host: host, room: room} do
      other = Player.from_user(user_fixture())
      other_pid = spawn_player()
      {:ok, _} = Room.join(code, other, other_pid)
      start_racing!(code)

      {:ok, _} = Room.finish(code, other.id, stats(20_000))
      kill(other_pid)
      assert_receive {:room_updated, %{players: [_host]}}

      Room.leave(code)
      sync(room)

      [game] = Repo.all(Game)
      rows = Map.new(Games.list_game_players(game), &{&1.user_id, &1})
      assert rows[other.user_id].ranking == 1
      assert rows[host.user_id].ranking == nil
    end

    test "isn't saved if everyone leaves before anyone finishes", %{code: code, room: room} do
      start_racing!(code)

      Room.leave(code)
      sync(room)

      assert Repo.all(Game) == []
    end
  end

  defp join_user(code) do
    player = Player.from_user(user_fixture())
    {:ok, _} = Room.join(code, player, spawn_player())
    player
  end

  # Also drops earlier broadcasts, so later assertions only see new ones
  defp start_racing!(code) do
    {:ok, %{status: :countdown}} = Room.start_round(code)
    assert_receive {:room_updated, %{status: :racing}}
    flush_updates()
  end

  defp flush_updates do
    receive do
      {:room_updated, _} -> flush_updates()
    after
      0 -> :ok
    end
  end

  # Waits until the room has handled everything sent to it so far. An empty
  # room may stop, which is fine.
  defp sync(room) do
    :sys.get_state(room)
  catch
    :exit, _ -> :stopped
  end

  defp stats(play_ms), do: %{wpm: 60, play_ms: play_ms, characters_typed: 100, errors: 0}

  defp spawn_player, do: spawn(fn -> Process.sleep(:infinity) end)

  defp kill(pid) do
    ref = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, :process, _, _}
  end
end
