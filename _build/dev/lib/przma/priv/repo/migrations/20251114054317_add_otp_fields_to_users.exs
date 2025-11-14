defmodule Przma.Repo.Migrations.AddOtpFieldsToUsers do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :otp_code, :string
      add :otp_expires_at, :utc_datetime
      add :otp_used, :boolean, default: false, null: false
    end

    # Add index for faster OTP lookups
    create index(:users, [:otp_code])
  end
end
