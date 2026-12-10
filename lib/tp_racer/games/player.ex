#
# doker compose exec web iex -S mix
#
# alias TpRacer.Games.Player
# Player.guest("abc2xyz", "bread")
# => %Player{id: "guest:abc2xyz", user_id: nil, name: "bread"}
# Player.from_user(%{id: 7, email: "dude@example.com"})
# => %Player{id: "user:7", user_id: 7, name: "dude"}

defmodule TpRacer.Games.Player do
  @moduledoc """
  Someone in a room: a signed in user or a guest

  Rooms only know about players, not accounts `id` is what rooms key
  players by, and only players with a `user_id` get their stats saved.
  """

  defstruct [:id, :user_id, :name]

  @doc "Builds a player for a signed-in user."
  def from_user(user) do
    %__MODULE__{id: "user:#{user.id}", user_id: user.id, name: display_name(user)}
  end

  @doc "Builds a player for a guest, identified by a random id from their session."
  def guest(guest_id, name) do
    %__MODULE__{id: "guest:#{guest_id}", user_id: nil, name: name}
  end

  @doc "Returns `true` when the player has no account."
  def guest?(%__MODULE__{user_id: user_id}), do: user_id == nil

  # Falls back to the email's local part for maps without a username
  defp display_name(%{username: username}) when is_binary(username), do: username

  defp display_name(user) do
    user.email
    |> String.split("@")
    |> hd()
  end
end
