defmodule SymphonyElixir.Jira.ClientTest do
  use SymphonyElixir.TestSupport

  alias SymphonyElixir.Jira.Client
  alias SymphonyElixir.Tracker.Issue

  test "normalize_issue_for_test maps Jira fields to Tracker.Issue" do
    jira_issue = %{
      "key" => "PROJ-123",
      "self" => "https://company.atlassian.net/rest/api/3/issue/10001",
      "fields" => %{
        "summary" => "Fix the login bug",
        "description" => %{
          "type" => "doc",
          "version" => 1,
          "content" => [
            %{
              "type" => "paragraph",
              "content" => [
                %{"type" => "text", "text" => "Users cannot log in after password reset."}
              ]
            }
          ]
        },
        "priority" => %{"id" => "2", "name" => "High"},
        "status" => %{"name" => "In Progress"},
        "assignee" => %{"accountId" => "abc123", "displayName" => "Jane"},
        "labels" => ["bug", "urgent"],
        "issuelinks" => []
      }
    }

    issue = Client.normalize_issue_for_test(jira_issue)

    assert %Issue{} = issue
    assert issue.id == "PROJ-123"
    assert issue.identifier == "PROJ-123"
    assert issue.title == "Fix the login bug"
    assert issue.description == "Users cannot log in after password reset."
    assert issue.priority == 2
    assert issue.state == "In Progress"
    assert issue.assignee_id == "abc123"
    assert issue.labels == ["bug", "urgent"]
    assert issue.blocked_by == []
    assert issue.branch_name == "proj-123-fix-the-login-bug"
    assert issue.url == "https://company.atlassian.net"
  end

  test "normalize_issue_for_test handles nil description" do
    jira_issue = %{
      "key" => "PROJ-456",
      "self" => "https://company.atlassian.net/rest/api/3/issue/10002",
      "fields" => %{
        "summary" => "No description issue",
        "description" => nil,
        "priority" => %{"id" => "3"},
        "status" => %{"name" => "Todo"},
        "assignee" => nil,
        "labels" => [],
        "issuelinks" => []
      }
    }

    issue = Client.normalize_issue_for_test(jira_issue)

    assert issue.description == nil
    assert issue.assignee_id == nil
  end

  test "normalize_issue_for_test extracts blockers from issuelinks" do
    jira_issue = %{
      "key" => "PROJ-789",
      "self" => "https://company.atlassian.net/rest/api/3/issue/10003",
      "fields" => %{
        "summary" => "Blocked task",
        "description" => nil,
        "priority" => %{"id" => "1"},
        "status" => %{"name" => "Todo"},
        "assignee" => nil,
        "labels" => [],
        "issuelinks" => [
          %{
            "type" => %{"inward" => "is blocked by", "outward" => "blocks"},
            "inwardIssue" => %{
              "key" => "PROJ-100",
              "fields" => %{"status" => %{"name" => "In Progress"}}
            }
          },
          %{
            "type" => %{"inward" => "relates to", "outward" => "relates to"},
            "inwardIssue" => %{
              "key" => "PROJ-101",
              "fields" => %{"status" => %{"name" => "Done"}}
            }
          }
        ]
      }
    }

    issue = Client.normalize_issue_for_test(jira_issue)

    assert length(issue.blocked_by) == 1
    assert hd(issue.blocked_by).id == "PROJ-100"
    assert hd(issue.blocked_by).state == "In Progress"
  end

  test "normalize_issue_for_test returns nil for invalid input" do
    assert Client.normalize_issue_for_test(%{}) == nil
    assert Client.normalize_issue_for_test(%{"key" => "PROJ-1"}) == nil
  end

  test "extract_adf_text_for_test extracts plain text from ADF document" do
    adf = %{
      "type" => "doc",
      "version" => 1,
      "content" => [
        %{
          "type" => "paragraph",
          "content" => [
            %{"type" => "text", "text" => "First paragraph."}
          ]
        },
        %{
          "type" => "paragraph",
          "content" => [
            %{"type" => "text", "text" => "Second "},
            %{"type" => "text", "text" => "paragraph."}
          ]
        }
      ]
    }

    text = Client.extract_adf_text_for_test(adf)
    assert text == "First paragraph.\nSecond paragraph."
  end

  test "extract_adf_text_for_test returns empty string for nil or empty" do
    assert Client.extract_adf_text_for_test(%{}) == ""
    assert Client.extract_adf_text_for_test(%{"content" => []}) == ""
  end

  test "normalize_issue_for_test parses string priority" do
    jira_issue = %{
      "key" => "PROJ-10",
      "self" => "https://co.atlassian.net/rest/api/3/issue/10",
      "fields" => %{
        "summary" => "Test",
        "description" => nil,
        "priority" => %{"id" => "5"},
        "status" => %{"name" => "Todo"},
        "assignee" => nil,
        "labels" => [],
        "issuelinks" => []
      }
    }

    issue = Client.normalize_issue_for_test(jira_issue)
    assert issue.priority == 5
  end

  test "search uses /rest/api/3/search/jql endpoint" do
    assert Client.search_endpoint_for_test() == "/rest/api/3/search/jql"
  end

  test "search fields are a comma-separated string for GET query params" do
    fields = Client.search_fields_for_test()
    assert is_binary(fields)
    field_list = String.split(fields, ",")
    assert "summary" in field_list
    assert "status" in field_list
    assert "description" in field_list
    assert "priority" in field_list
    assert "assignee" in field_list
    assert "labels" in field_list
    assert "issuelinks" in field_list
  end

  test "search query string is URL-encoded with correct structure" do
    qs = Client.build_search_query_string_for_test("project = SK")
    params = URI.decode_query(qs)

    assert params["jql"] == "project = SK"
    assert params["startAt"] == "0"
    assert String.to_integer(params["maxResults"]) > 0
    assert is_binary(params["fields"])
    assert params["fields"] =~ "summary"
  end

  test "search query string respects startAt for pagination" do
    qs = Client.build_search_query_string_for_test("project = SK", 50)
    params = URI.decode_query(qs)
    assert params["startAt"] == "50"
  end

  test "normalize_issue_for_test derives branch name from key and title" do
    jira_issue = %{
      "key" => "PROJ-42",
      "self" => "https://co.atlassian.net/rest/api/3/issue/42",
      "fields" => %{
        "summary" => "Add User Authentication!",
        "description" => nil,
        "priority" => %{"id" => "3"},
        "status" => %{"name" => "Todo"},
        "assignee" => nil,
        "labels" => [],
        "issuelinks" => []
      }
    }

    issue = Client.normalize_issue_for_test(jira_issue)
    assert issue.branch_name == "proj-42-add-user-authentication"
  end
end
