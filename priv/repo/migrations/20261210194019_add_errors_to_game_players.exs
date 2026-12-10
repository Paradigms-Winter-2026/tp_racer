defmodule TpRacer.Repo.Migrations.AddErrorsToGamePlayers do
  use Ecto.Migration

  def up do
    alter table(:game_players) do
      add(:errors, :integer, null: true)
    end

    # Backfill existing finished rows: their real error count was never
    # recorded, so assume none (matches the old accuracy formula's
    # assumption that a finish meant everything was typed correctly).
    execute("UPDATE game_players SET errors = 0 WHERE play_ms IS NOT NULL")

    drop(constraint(:game_players, :consistent_nullability))

    create constraint(:game_players, :consistent_nullability,
             check: """
             (play_ms IS NULL AND ranking IS NULL AND characters_typed IS NULL AND errors IS NULL)
             OR
             (play_ms IS NOT NULL AND ranking IS NOT NULL AND characters_typed IS NOT NULL AND errors IS NOT NULL)
             """
           )
  end

  def down do
    drop(constraint(:game_players, :consistent_nullability))

    create constraint(:game_players, :consistent_nullability,
             check: """
             (play_ms IS NULL AND ranking IS NULL AND characters_typed IS NULL)
             OR
             (play_ms IS NOT NULL AND ranking IS NOT NULL AND characters_typed IS NOT NULL)
             """
           )

    alter table(:game_players) do
      remove(:errors)
    end
  end
end
