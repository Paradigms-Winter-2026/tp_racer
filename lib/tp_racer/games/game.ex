defmodule TpRacer.Games.Game do
  use Ecto.Schema
  import Ecto.Changeset

  schema "games" do
    field :start_time, :utc_datetime

    # The game customization option: how many words to get from the word bank
    # For UI only (sorting/grouping games), not for calculating WPM.
    field :word_count, :integer

    # This one is for WPM. A word is defined as 5 characters.
    field :character_count, :integer

    has_many :game_players, TpRacer.Games.GamePlayer
  end

  @doc """
  Validates a new game. `start_time` is optional; the database fills in
  the current time when it's missing.
  """
  def changeset(game, attrs) do
    game
    |> cast(attrs, [:start_time, :word_count, :character_count])
    |> validate_required([:word_count, :character_count])
    |> validate_number(:word_count, greater_than: 0)
    |> validate_number(:character_count, greater_than: 0)
  end
end
