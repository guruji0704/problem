defmodule PrzmaWeb.AuthLive.Register do
  use Phoenix.LiveView
  use PrzmaWeb, :live_view
  import PrzmaWeb.CoreComponents

  alias Przma.Accounts
  require Logger

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Sign Up")
     |> assign(:form, to_form(%{
       "first_name" => "",
       "last_name" => "",
       "username" => "",
       "email" => "",
       "password" => "",
       "password_confirmation" => ""
     }, as: :register))
     |> assign(:errors, %{})
     |> assign(:loading, false)}
  end

  @impl true
  def handle_event("validate", %{"register" => params}, socket) do
    form = to_form(params, as: :register)
    {:noreply, assign(socket, :form, form)}
  end

  @impl true
  def handle_event("submit", %{"register" => params}, socket) do
    socket = assign(socket, :loading, true)

    case Accounts.create_user(params) do
      {:ok, user} ->
        # Generate OTP using the Accounts context function
        case Accounts.generate_and_update_otp(user) do
          {:ok, updated_user} ->
            # Send OTP email - the code is already in updated_user.otp_code
            case Accounts.send_otp_email(updated_user, updated_user.otp_code) do
              :ok ->
                Logger.info("OTP sent successfully to user #{user.id}")
                {:noreply,
                 socket
                 |> put_flash(:info, "Account created! OTP sent to your email for verification.")
                 |> push_navigate(to: ~p"/otp_verify/#{user.id}")}

              {:error, reason} ->
                Logger.error("Failed to send OTP email: #{inspect(reason)}")
                {:noreply,
                 socket
                 |> assign(:loading, false)
                 |> assign(:errors, %{general: ["Account created but failed to send OTP email. Please try resending."]})
                 |> push_navigate(to: ~p"/otp_verify/#{user.id}")}
            end

          {:error, changeset} ->
            Logger.error("Failed to generate OTP: #{inspect(changeset)}")
            {:noreply,
             socket
             |> assign(:loading, false)
             |> assign(:errors, %{general: ["Failed to generate OTP. Please try again."]})
             |> put_flash(:error, "Failed to generate OTP")}
        end

      {:error, %Ecto.Changeset{} = changeset} ->
        errors = changeset_errors_to_map(changeset)

        {:noreply,
         socket
         |> assign(:loading, false)
         |> assign(:errors, errors)
         |> put_flash(:error, "Please correct the errors below")}
    end
  end

  defp changeset_errors_to_map(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Regex.replace(~r"%{(\w+)}", msg, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="min-h-screen bg-gradient-to-br from-blue-50 to-indigo-100 flex items-center justify-center p-4">
      <div class="w-full max-w-md p-8 bg-white rounded-lg shadow-lg">
        <div class="mb-8 text-center">
          <h2 class="text-3xl font-bold text-gray-900">Create Account</h2>
          <p class="mt-2 text-gray-600">Sign up to get started</p>
        </div>

        <.form for={@form} phx-submit="submit" phx-change="validate" class="space-y-4">
          <div class="grid grid-cols-2 gap-4">
            <div>
              <.label for="first_name">First Name</.label>
              <.input field={@form[:first_name]} type="text" required />
              <%= if error = @errors[:first_name] do %>
                <p class="mt-1 text-sm text-red-600"><%= List.first(error) %></p>
              <% end %>
            </div>
            <div>
              <.label for="last_name">Last Name</.label>
              <.input field={@form[:last_name]} type="text" required />
              <%= if error = @errors[:last_name] do %>
                <p class="mt-1 text-sm text-red-600"><%= List.first(error) %></p>
              <% end %>
            </div>
          </div>

          <div>
            <.label for="username">Username</.label>
            <.input field={@form[:username]} type="text" required autocomplete="username" />
            <%= if error = @errors[:username] do %>
              <p class="mt-1 text-sm text-red-600"><%= List.first(error) %></p>
            <% end %>
          </div>

          <div>
            <.label for="email">Email</.label>
            <.input field={@form[:email]} type="email" required autocomplete="email" />
            <%= if error = @errors[:email] do %>
              <p class="mt-1 text-sm text-red-600"><%= List.first(error) %></p>
            <% end %>
          </div>

          <div>
            <.label for="password">Password</.label>
            <.input field={@form[:password]} type="password" required autocomplete="new-password" />
            <p class="mt-1 text-xs text-gray-500">
              Min 8 characters, with uppercase, lowercase, and number
            </p>
            <%= if error = @errors[:password] do %>
              <p class="mt-1 text-sm text-red-600"><%= List.first(error) %></p>
            <% end %>
          </div>

          <div>
            <.label for="password_confirmation">Confirm Password</.label>
            <.input field={@form[:password_confirmation]} type="password" required autocomplete="new-password" />
            <%= if error = @errors[:password_confirmation] do %>
              <p class="mt-1 text-sm text-red-600"><%= List.first(error) %></p>
            <% end %>
          </div>

          <%= if error = @errors[:general] do %>
            <div class="p-4 bg-red-50 border border-red-200 rounded-md">
              <p class="text-sm text-red-600"><%= List.first(error) %></p>
            </div>
          <% end %>

          <.button type="submit" disabled={@loading} class="w-full" phx-disable-with="Creating account...">
            <%= if @loading do %>
              <span class="inline-block animate-spin mr-2">⏳</span> Creating account...
            <% else %>
              Create Account
            <% end %>
          </.button>
        </.form>

        <div class="mt-6 text-center">
          <p class="text-gray-600">
            Already have an account?
            <.link navigate={~p"/auth/login"} class="text-blue-600 hover:text-blue-700 font-medium">
              Sign in
            </.link>
          </p>
        </div>
      </div>
    </div>
    """
  end
end
