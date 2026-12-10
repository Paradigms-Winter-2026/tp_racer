defmodule TpRacer.Games.Game do
  use Ecto.Schema
  import Ecto.Changeset

  schema "games" do
    # When the race starts. Players' play_ms is measured from here.
    # `nil` while the game is waiting to start, so lobby time is not counted.
    # Set by `Games.start_game/2` on the app server (not the database) so that
    # it comes from the same clock as the finish time in `Games.finish_game/3`.
    field :start_time, :utc_datetime_usec

    # The game customization option: how many words to get from the word bank
    # For UI only (sorting/grouping games), not for calculating WPM.
    field :word_count, :integer

    # This one is for WPM. A word is defined as 5 characters.
    field :character_count, :integer

    has_many :game_players, TpRacer.Games.GamePlayer
  end

  @doc false
  def changeset(game, attrs) do
    game
    |> cast(attrs, [:word_count, :character_count])
    |> validate_required([:word_count, :character_count])
    |> validate_number(:word_count, greater_than: 0)
    |> validate_number(:character_count, greater_than: 0)
  end
end
