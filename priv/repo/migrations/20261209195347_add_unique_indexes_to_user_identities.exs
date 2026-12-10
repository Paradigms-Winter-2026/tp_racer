defmodule TpRacer.Repo.Migrations.AddUniqueIndexesToUserIdentities do
  use Ecto.Migration

  def change do
    create unique_index(:user_identities, [:user_id, :provider])
  end
end
