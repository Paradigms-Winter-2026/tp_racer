defmodule TpRacer.Games.GamePlayer do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key false
  schema "game_players" do
    belongs_to :game, TpRacer.Games.Game, primary_key: true
    belongs_to :user, TpRacer.Accounts.User, primary_key: true

    # All these are null if the player does not finish the game.

    # For WPM and total play time
    field :play_ms, :integer
    field :ranking, :integer
    # Including wrong ones
    field :characters_typed, :integer
    # Wrong keystrokes among characters_typed (a wrong word still advances
    # instead of trapping the player, so this can't be derived from
    # characters_typed and the game's character_count alone)
    field :errors, :integer

    # Can be derived:
    # 	correct = characters_typed - errors
    # 	accuracy = correct * 100.0 / characters_typed
    # 	raw WPM = (characters_typed / 5.0) / (play_ms / 60000.0)
    # 	net WPM = (correct / 5.0) / (play_ms / 60000.0)
    # play_ms and ranking are never taken from the client:
    # `Games.finish_game/3` derives both on the server.
  end

  @doc """
  Changeset for recording a finished game. Only `characters_typed` and
  `errors` come from `attrs`; `play_ms` and `ranking` are derived on the
  server and passed in by the context, and `game_id`/`user_id` are set by
  it too.
  """
  def result_changeset(%__MODULE__{} = game_player, attrs, play_ms, ranking) do
    game_player
    |> cast(attrs, [:characters_typed, :errors])
    |> put_change(:play_ms, play_ms)
    |> put_change(:ranking, ranking)
    |> validate_required([:play_ms, :ranking, :characters_typed, :errors])
    |> validate_number(:play_ms, greater_than: 0)
    |> validate_number(:ranking, greater_than_or_equal_to: 1)
    |> validate_number(:characters_typed, greater_than_or_equal_to: 0)
    |> validate_number(:errors, greater_than_or_equal_to: 0)
    |> check_constraint(:play_ms, name: :consistent_nullability)
    |> check_constraint(:play_ms,
      name: :game_players_result_immutable,
      message: "result has already been recorded"
    )
  end
end
