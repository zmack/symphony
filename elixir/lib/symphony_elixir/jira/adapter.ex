defmodule SymphonyElixir.Jira.Adapter do
  @moduledoc """
  Jira Cloud-backed tracker adapter.
  """

  @behaviour SymphonyElixir.Tracker

  alias SymphonyElixir.Jira.Client

  @spec fetch_candidate_issues() :: {:ok, [term()]} | {:error, term()}
  def fetch_candidate_issues, do: client_module().fetch_candidate_issues()

  @spec fetch_issues_by_states([String.t()]) :: {:ok, [term()]} | {:error, term()}
  def fetch_issues_by_states(states), do: client_module().fetch_issues_by_states(states)

  @spec fetch_issue_states_by_ids([String.t()]) :: {:ok, [term()]} | {:error, term()}
  def fetch_issue_states_by_ids(issue_ids), do: client_module().fetch_issue_states_by_ids(issue_ids)

  @spec create_comment(String.t(), String.t()) :: :ok | {:error, term()}
  def create_comment(issue_id, body) when is_binary(issue_id) and is_binary(body) do
    adf_body = %{
      "body" => %{
        "type" => "doc",
        "version" => 1,
        "content" => [
          %{
            "type" => "paragraph",
            "content" => [
              %{"type" => "text", "text" => body}
            ]
          }
        ]
      }
    }

    case client_module().rest_request("POST", "/rest/api/3/issue/#{issue_id}/comment", adf_body) do
      {:ok, %{status: status}} when status in 200..299 ->
        :ok

      {:ok, response} ->
        {:error, {:comment_create_failed, response.status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @spec update_issue_state(String.t(), String.t()) :: :ok | {:error, term()}
  def update_issue_state(issue_id, state_name) when is_binary(issue_id) and is_binary(state_name) do
    with {:ok, transition_id} <- find_transition(issue_id, state_name) do
      payload = %{"transition" => %{"id" => transition_id}}

      case client_module().rest_request("POST", "/rest/api/3/issue/#{issue_id}/transitions", payload) do
        {:ok, %{status: status}} when status in 200..299 ->
          :ok

        {:ok, response} ->
          {:error, {:issue_update_failed, response.status}}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp find_transition(issue_id, target_state_name) do
    case client_module().rest_request("GET", "/rest/api/3/issue/#{issue_id}/transitions", nil) do
      {:ok, %{status: 200, body: %{"transitions" => transitions}}} when is_list(transitions) ->
        normalized_target = String.downcase(String.trim(target_state_name))

        case Enum.find(transitions, fn t ->
               name = get_in(t, ["to", "name"]) || t["name"] || ""
               String.downcase(String.trim(name)) == normalized_target
             end) do
          %{"id" => id} -> {:ok, id}
          nil -> {:error, {:transition_not_found, target_state_name}}
        end

      {:ok, %{status: status}} ->
        {:error, {:transition_lookup_failed, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp client_module do
    Application.get_env(:symphony_elixir, :jira_client_module, Client)
  end
end
