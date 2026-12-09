defmodule TpRacer.Repo.Migrations.AddUsernameToUsers do
  use Ecto.Migration

  def up do
    alter table(:users) do
      add :username, :citext
    end

    # Existing users will have username 'user_<id>'.
    execute "UPDATE users SET username = 'user_' || id"

    alter table(:users) do
      modify :username, :citext, null: false
    end

    create unique_index(:users, [:username])
  end

  def down do
    drop unique_index(:users, [:username])

    alter table(:users) do
      remove :username
    end
  end
end
