defmodule TpRacer.Repo.Migrations.StoreGameStartTimeWithMicroseconds do
  use Ecto.Migration

  # The server derives each player's play_ms from games.start_time, so it
  # needs sub-second precision (it was timestamp(0), i.e. whole seconds).

  def change do
    alter table(:games) do
      modify(:start_time, :utc_datetime_usec,
        null: false,
        default: fragment("timezone('UTC', now())"),
        from: {:utc_datetime, null: false, default: fragment("timezone('UTC', now())")}
      )
    end
  end
end
