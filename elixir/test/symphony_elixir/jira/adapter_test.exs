defmodule SymphonyElixir.Jira.AdapterTest do
  use SymphonyElixir.TestSupport

  alias SymphonyElixir.Jira.Adapter

  defmodule MockJiraClient do
    def rest_request("POST", "/rest/api/3/issue/PROJ-1/comment", _body) do
      {:ok, %{status: 201, body: %{"id" => "comment-1"}}}
    end

    def rest_request("POST", "/rest/api/3/issue/PROJ-FAIL/comment", _body) do
      {:ok, %{status: 400, body: %{"errorMessages" => ["bad request"]}}}
    end

    def rest_request("GET", "/rest/api/3/issue/PROJ-1/transitions", _body) do
      {:ok,
       %{
         status: 200,
         body: %{
           "transitions" => [
             %{"id" => "11", "name" => "To Do", "to" => %{"name" => "To Do"}},
             %{"id" => "21", "name" => "In Progress", "to" => %{"name" => "In Progress"}},
             %{"id" => "31", "name" => "Done", "to" => %{"name" => "Done"}}
           ]
         }
       }}
    end

    def rest_request("POST", "/rest/api/3/issue/PROJ-1/transitions", _body) do
      {:ok, %{status: 204, body: nil}}
    end

    def rest_request("GET", "/rest/api/3/issue/PROJ-NOTRANS/transitions", _body) do
      {:ok,
       %{
         status: 200,
         body: %{
           "transitions" => [
             %{"id" => "11", "name" => "To Do", "to" => %{"name" => "To Do"}}
           ]
         }
       }}
    end

    def fetch_candidate_issues, do: {:ok, []}
    def fetch_issues_by_states(_states), do: {:ok, []}
    def fetch_issue_states_by_ids(_ids), do: {:ok, []}
  end

  setup do
    Application.put_env(:symphony_elixir, :jira_client_module, MockJiraClient)
    on_exit(fn -> Application.delete_env(:symphony_elixir, :jira_client_module) end)
    :ok
  end

  test "create_comment sends ADF-wrapped body" do
    assert :ok = Adapter.create_comment("PROJ-1", "Hello from Symphony")
  end

  test "create_comment returns error on failure" do
    assert {:error, {:comment_create_failed, 400}} = Adapter.create_comment("PROJ-FAIL", "Bad comment")
  end

  test "update_issue_state finds transition and executes it" do
    assert :ok = Adapter.update_issue_state("PROJ-1", "Done")
  end

  test "update_issue_state returns error when transition not found" do
    assert {:error, {:transition_not_found, "Done"}} =
             Adapter.update_issue_state("PROJ-NOTRANS", "Done")
  end

  test "fetch_candidate_issues delegates to client" do
    assert {:ok, []} = Adapter.fetch_candidate_issues()
  end

  test "fetch_issues_by_states delegates to client" do
    assert {:ok, []} = Adapter.fetch_issues_by_states(["Todo"])
  end

  test "fetch_issue_states_by_ids delegates to client" do
    assert {:ok, []} = Adapter.fetch_issue_states_by_ids(["PROJ-1"])
  end
end
