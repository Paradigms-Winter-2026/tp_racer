defmodule TpRacer.Repo.Migrations.MakeGameStartTimeNullable do
  use Ecto.Migration

  # start_time used to default to the insert time, so it included the time
  # spent waiting in the lobby. It is now NULL until the race actually
  # starts, and set by `Games.start_game/2`.

  def change do
    alter table(:games) do
      modify(:start_time, :utc_datetime_usec,
        null: true,
        default: nil,
        from: {:utc_datetime_usec, null: false, default: fragment("timezone('UTC', now())")}
      )
    end
  end
end
