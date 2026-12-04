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

    # Can be derived:
    # 	accuracy = game.character_count * 100.0 / characters_typed
    # 	raw WPM = (characters_typed / 5.0) / (play_ms / 60000.0)
    # 	net WPM = (game.character_count / 5.0) / (play_ms / 60000.0)
    # Technically ranking is also derivable (row index order by play_ms),
    # but it's easier to just store.
  end

  @doc """
  Changeset for recording a finished game. `game_id` and `user_id` are never
  cast; they are set by the context.
  """
  def result_changeset(game_player, attrs) do
    game_player
    |> cast(attrs, [:play_ms, :ranking, :characters_typed])
    |> validate_required([:play_ms, :ranking, :characters_typed])
    |> validate_number(:play_ms, greater_than: 0)
    |> validate_number(:ranking, greater_than_or_equal_to: 1)
    |> validate_number(:characters_typed, greater_than: 0)
    |> check_constraint(:play_ms, name: :consistent_nullability)
    |> check_constraint(:play_ms,
      name: :game_players_result_immutable,
      message: "result has already been recorded"
    )
  end
end
