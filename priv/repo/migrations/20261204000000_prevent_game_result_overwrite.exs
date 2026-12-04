defmodule TpRacer.Repo.Migrations.PreventGameResultOverwrite do
  use Ecto.Migration

  # Once a player's result is recorded (play_ms, ranking and characters_typed
  # are set together, see the :consistent_nullability check), it is final.
  # This trigger rejects any UPDATE that would change a recorded result,
  # so it holds no matter which code path (or manual SQL) writes the row.
  #
  # Rows can still be deleted (e.g. via ON DELETE CASCADE when a user or
  # game is removed).

  def up do
    execute """
    CREATE FUNCTION game_players_prevent_result_overwrite() RETURNS trigger AS $$
    BEGIN
      IF OLD.play_ms IS NOT NULL AND (
        NEW.play_ms IS DISTINCT FROM OLD.play_ms
        OR NEW.ranking IS DISTINCT FROM OLD.ranking
        OR NEW.characters_typed IS DISTINCT FROM OLD.characters_typed
        OR NEW.game_id IS DISTINCT FROM OLD.game_id
        OR NEW.user_id IS DISTINCT FROM OLD.user_id
      ) THEN
        RAISE EXCEPTION 'game result already recorded for game % and user %', OLD.game_id, OLD.user_id
          USING ERRCODE = 'check_violation',
                CONSTRAINT = 'game_players_result_immutable';
      END IF;

      RETURN NEW;
    END;
    $$ LANGUAGE plpgsql;
    """

    execute """
    CREATE TRIGGER game_players_result_immutable
    BEFORE UPDATE ON game_players
    FOR EACH ROW
    EXECUTE FUNCTION game_players_prevent_result_overwrite();
    """
  end

  def down do
    execute "DROP TRIGGER game_players_result_immutable ON game_players;"
    execute "DROP FUNCTION game_players_prevent_result_overwrite();"
  end
end
