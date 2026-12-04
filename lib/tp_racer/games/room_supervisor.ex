# Verify Supervisor creates/autoclose room
#
# alias TpRacer.Games.{Room, RoomSupervisor}
# {:ok, code} = RoomSupervisor.open_room(1)
# Room.exists?(code)    # => true
# wait 60 seconds
# Room.exists?(code)    # => false

defmodule TpRacer.Games.RoomSupervisor do
  @moduledoc """
  Starts one `TpRacer.Games.Room` per open room.

  Rooms register in `TpRacer.Games.RoomRegistry` under their invite code,
  taken codes will fail with an `:already_started` atom and try another
  """

  use DynamicSupervisor

  alias TpRacer.Games.{InviteCode, Room}

  @max_attempts 5

  def start_link(arg) do
    DynamicSupervisor.start_link(__MODULE__, arg, name: __MODULE__)
  end

  @doc "Open a room hosted by `host_id` and return an invite code"
  def open_room(host_id, opts \\ []) do
    open_room(host_id, opts, @max_attempts)
  end

  @impl true
  def init(_arg) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  defp open_room(_host_id, _opts, 0), do: {:error, :no_code_available}

  defp open_room(host_id, opts, attempts) do
    code = InviteCode.generate()
    room_opts = Keyword.merge(opts, code: code, host_id: host_id)

    case DynamicSupervisor.start_child(__MODULE__, {Room, room_opts}) do
      {:ok, _pid} -> {:ok, code}
      {:error, {:already_started, _pid}} -> open_room(host_id, opts, attempts - 1)
      {:error, reason} -> {:error, reason}
    end
  end
end
