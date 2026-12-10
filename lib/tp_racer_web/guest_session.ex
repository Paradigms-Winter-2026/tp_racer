defmodule TpRacerWeb.GuestSession do
  @moduledoc """
  Gives every browser session a stable guest id, so people can race without
  an account, and builds the `TpRacer.Games.Player` for a LiveView.

  Plugged into the `:browser` pipeline (not just the room routes) because
  live navigation between pages reuses the session from the first page load
  and never runs plugs again.
  """

  import Plug.Conn

  alias TpRacer.Accounts.Scope
  alias TpRacer.Games.Player

  @session_key "guest_id"

  def init(opts), do: opts

  def call(conn, _opts) do
    if get_session(conn, @session_key) do
      conn
    else
      put_session(conn, @session_key, new_guest_id())
    end
  end

  @doc """
  Returns the player for a LiveView: the signed-in user if there is one,
  otherwise a guest built from the session's guest id.
  """
  def player(%Scope{user: user}, _session) when not is_nil(user), do: Player.from_user(user)

  def player(_scope, %{@session_key => guest_id}) do
    Player.guest(guest_id, "guest-" <> String.slice(guest_id, 0, 4))
  end

  defp new_guest_id, do: 8 |> :crypto.strong_rand_bytes() |> Base.encode16(case: :lower)
end
