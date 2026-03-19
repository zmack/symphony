defmodule SymphonyElixir.Jira.Client do
  @moduledoc """
  REST client for Jira Cloud API v3.
  """

  require Logger
  alias SymphonyElixir.{Config, Tracker.Issue}

  @issue_page_size 50
  @max_error_body_log_bytes 1_000

  @search_fields "summary,description,priority,status,assignee,labels,issuelinks"

  @spec fetch_candidate_issues() :: {:ok, [Issue.t()]} | {:error, term()}
  def fetch_candidate_issues do
    tracker = Config.settings!().tracker

    cond do
      is_nil(tracker.api_key) ->
        {:error, :missing_jira_api_token}

      is_nil(tracker.project_key) ->
        {:error, :missing_jira_project_key}

      true ->
        jql = candidate_jql(tracker)
        Logger.info("Jira candidate query: #{jql}")

        case do_search(jql) do
          {:ok, issues} ->
            Logger.info("Jira candidate query returned #{length(issues)} issue(s)")
            {:ok, issues}

          error ->
            error
        end
    end
  end

  @spec fetch_issues_by_states([String.t()]) :: {:ok, [Issue.t()]} | {:error, term()}
  def fetch_issues_by_states(state_names) when is_list(state_names) do
    normalized_states = Enum.map(state_names, &to_string/1) |> Enum.uniq()

    if normalized_states == [] do
      {:ok, []}
    else
      tracker = Config.settings!().tracker

      cond do
        is_nil(tracker.api_key) ->
          {:error, :missing_jira_api_token}

        is_nil(tracker.project_key) ->
          {:error, :missing_jira_project_key}

        true ->
          jql = states_jql(tracker.project_key, normalized_states)
          do_search(jql)
      end
    end
  end

  @spec fetch_issue_states_by_ids([String.t()]) :: {:ok, [Issue.t()]} | {:error, term()}
  def fetch_issue_states_by_ids(issue_ids) when is_list(issue_ids) do
    ids = Enum.uniq(issue_ids)

    case ids do
      [] ->
        {:ok, []}

      ids ->
        do_fetch_by_ids(ids)
    end
  end

  @spec rest_request(String.t(), String.t(), map() | nil) :: {:ok, map()} | {:error, term()}
  def rest_request(method, path, body \\ nil) do
    request_fun = &do_rest_request/3

    with {:ok, headers} <- auth_headers() do
      request_fun.(method, path, %{headers: headers, body: body})
    end
  end

  # --- Private ---

  defp candidate_jql(tracker) do
    project_key = tracker.project_key
    active_states = tracker.active_states
    states_clause = jql_in_clause(active_states)

    jql = "project = #{jql_escape(project_key)} AND status IN (#{states_clause})"

    case tracker.assignee do
      nil -> jql
      "me" -> jql <> " AND assignee = currentUser()"
      assignee -> jql <> " AND assignee = #{jql_escape(assignee)}"
    end
  end

  defp states_jql(project_key, state_names) do
    states_clause = jql_in_clause(state_names)
    "project = #{jql_escape(project_key)} AND status IN (#{states_clause})"
  end

  defp ids_jql(ids) do
    keys_clause = Enum.map_join(ids, ", ", &jql_escape/1)
    "key IN (#{keys_clause})"
  end

  defp jql_in_clause(values) do
    Enum.map_join(values, ", ", &jql_escape/1)
  end

  defp jql_escape(value) when is_binary(value) do
    "\"" <> String.replace(value, "\"", "\\\"") <> "\""
  end

  defp do_search(jql) do
    do_search_page(jql, 0, [])
  end

  defp do_search_page(jql, start_at, acc) do
    query_string = URI.encode_query(%{
      "jql" => jql,
      "startAt" => start_at,
      "maxResults" => @issue_page_size,
      "fields" => @search_fields
    })

    case rest_request("GET", "/rest/api/3/search/jql?#{query_string}") do
      {:ok, %{status: 200, body: body}} ->
        issues = decode_search_response(body)
        updated_acc = acc ++ issues

        total = Map.get(body, "total", 0)
        next_start = start_at + length(Map.get(body, "issues", []))

        if next_start < total do
          do_search_page(jql, next_start, updated_acc)
        else
          {:ok, updated_acc}
        end

      {:ok, response} ->
        Logger.error(
          "Jira search request failed status=#{response.status}" <>
            jira_error_context(response)
        )

        {:error, {:jira_api_status, response.status}}

      {:error, reason} ->
        Logger.error("Jira request failed: #{inspect(reason)}")
        {:error, {:jira_api_request, reason}}
    end
  end

  defp do_fetch_by_ids(ids) do
    do_fetch_by_ids_page(ids, [])
  end

  defp do_fetch_by_ids_page([], acc) do
    {:ok, acc}
  end

  defp do_fetch_by_ids_page(ids, acc) do
    {batch, rest} = Enum.split(ids, @issue_page_size)
    jql = ids_jql(batch)

    query_string = URI.encode_query(%{
      "jql" => jql,
      "startAt" => 0,
      "maxResults" => length(batch),
      "fields" => @search_fields
    })

    case rest_request("GET", "/rest/api/3/search/jql?#{query_string}") do
      {:ok, %{status: 200, body: body}} ->
        issues = decode_search_response(body)
        do_fetch_by_ids_page(rest, acc ++ issues)

      {:ok, response} ->
        Logger.error(
          "Jira fetch-by-ids request failed status=#{response.status}" <>
            jira_error_context(response)
        )

        {:error, {:jira_api_status, response.status}}

      {:error, reason} ->
        Logger.error("Jira fetch-by-ids request failed: #{inspect(reason)}")
        {:error, {:jira_api_request, reason}}
    end
  end

  defp decode_search_response(%{"issues" => issues}) when is_list(issues) do
    issues
    |> Enum.map(&normalize_issue/1)
    |> Enum.reject(&is_nil/1)
  end

  defp decode_search_response(_), do: []

  @doc false
  @spec search_endpoint_for_test() :: String.t()
  def search_endpoint_for_test, do: "/rest/api/3/search/jql"

  @doc false
  @spec search_fields_for_test() :: String.t()
  def search_fields_for_test, do: @search_fields

  @doc false
  @spec build_search_params_for_test(String.t(), integer()) :: map()
  def build_search_params_for_test(jql, start_at \\ 0) do
    %{
      "jql" => jql,
      "startAt" => start_at,
      "maxResults" => @issue_page_size,
      "fields" => @search_fields
    }
  end

  @doc false
  @spec build_search_query_string_for_test(String.t(), integer()) :: String.t()
  def build_search_query_string_for_test(jql, start_at \\ 0) do
    URI.encode_query(%{
      "jql" => jql,
      "startAt" => start_at,
      "maxResults" => @issue_page_size,
      "fields" => @search_fields
    })
  end

  @doc false
  @spec normalize_issue_for_test(map()) :: Issue.t() | nil
  def normalize_issue_for_test(issue), do: normalize_issue(issue)

  defp normalize_issue(%{"key" => key, "fields" => fields} = issue) when is_map(fields) do
    %Issue{
      id: key,
      identifier: key,
      title: get_in(fields, ["summary"]),
      description: extract_description(fields),
      priority: parse_priority(get_in(fields, ["priority", "id"])),
      state: get_in(fields, ["status", "name"]),
      branch_name: derive_branch_name(key, get_in(fields, ["summary"])),
      url: build_issue_url(issue),
      assignee_id: get_in(fields, ["assignee", "accountId"]),
      blocked_by: extract_blockers(fields),
      labels: extract_labels(fields),
      assigned_to_worker: true,
      created_at: nil,
      updated_at: nil
    }
  end

  defp normalize_issue(_), do: nil

  defp extract_description(%{"description" => desc}) when is_map(desc) do
    extract_adf_text(desc)
  end

  defp extract_description(%{"description" => desc}) when is_binary(desc), do: desc
  defp extract_description(_), do: nil

  @doc false
  @spec extract_adf_text_for_test(map()) :: String.t()
  def extract_adf_text_for_test(adf), do: extract_adf_text(adf)

  defp extract_adf_text(%{"content" => content}) when is_list(content) do
    content
    |> Enum.map(&extract_adf_node_text/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end

  defp extract_adf_text(_), do: ""

  defp extract_adf_node_text(%{"type" => "text", "text" => text}) when is_binary(text), do: text

  defp extract_adf_node_text(%{"content" => content}) when is_list(content) do
    Enum.map_join(content, "", &extract_adf_node_text/1)
  end

  defp extract_adf_node_text(_), do: ""

  defp extract_labels(%{"labels" => labels}) when is_list(labels) do
    labels
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&String.downcase/1)
  end

  defp extract_labels(_), do: []

  defp extract_blockers(%{"issuelinks" => links}) when is_list(links) do
    Enum.flat_map(links, fn
      %{"type" => %{"inward" => inward}, "inwardIssue" => blocker}
      when is_binary(inward) and is_map(blocker) ->
        if String.downcase(String.trim(inward)) == "is blocked by" do
          [
            %{
              id: blocker["key"],
              identifier: blocker["key"],
              state: get_in(blocker, ["fields", "status", "name"])
            }
          ]
        else
          []
        end

      _ ->
        []
    end)
  end

  defp extract_blockers(_), do: []

  defp parse_priority(priority) when is_binary(priority) do
    case Integer.parse(priority) do
      {n, _} -> n
      :error -> nil
    end
  end

  defp parse_priority(priority) when is_integer(priority), do: priority
  defp parse_priority(_), do: nil

  defp derive_branch_name(key, nil), do: String.downcase(key)

  defp derive_branch_name(key, title) do
    slug =
      title
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, "-")
      |> String.trim("-")
      |> String.slice(0, 50)

    "#{String.downcase(key)}-#{slug}"
  end

  defp build_issue_url(%{"self" => self_url}) when is_binary(self_url) do
    case URI.parse(self_url) do
      %URI{scheme: scheme, host: host} when is_binary(scheme) and is_binary(host) ->
        "#{scheme}://#{host}"

      _ ->
        nil
    end
  end

  defp build_issue_url(_), do: nil

  defp auth_headers do
    tracker = Config.settings!().tracker

    case {tracker.api_key, tracker.email} do
      {nil, _} ->
        {:error, :missing_jira_api_token}

      {_, nil} ->
        {:error, :missing_jira_email}

      {api_key, email} ->
        encoded = Base.encode64("#{email}:#{api_key}")

        {:ok,
         [
           {"Authorization", "Basic #{encoded}"},
           {"Content-Type", "application/json"},
           {"Accept", "application/json"}
         ]}
    end
  end

  defp do_rest_request(method, path, opts) do
    tracker = Config.settings!().tracker
    base_url = String.trim_trailing(tracker.endpoint || "", "/")
    url = base_url <> path
    headers = opts.headers

    req_opts = [
      headers: headers,
      connect_options: [timeout: 30_000]
    ]

    case String.upcase(method) do
      "GET" ->
        Req.get(url, req_opts)

      "POST" ->
        Req.post(url, Keyword.put(req_opts, :json, opts.body))

      "PUT" ->
        Req.put(url, Keyword.put(req_opts, :json, opts.body))

      "DELETE" ->
        Req.delete(url, req_opts)

      other ->
        {:error, {:unsupported_method, other}}
    end
  end

  defp jira_error_context(response) do
    body =
      response
      |> Map.get(:body)
      |> summarize_error_body()

    " body=" <> body
  end

  defp summarize_error_body(body) when is_binary(body) do
    body
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
    |> truncate_error_body()
    |> inspect()
  end

  defp summarize_error_body(body) do
    body
    |> inspect(limit: 20, printable_limit: @max_error_body_log_bytes)
    |> truncate_error_body()
  end

  defp truncate_error_body(body) when is_binary(body) do
    if byte_size(body) > @max_error_body_log_bytes do
      binary_part(body, 0, @max_error_body_log_bytes) <> "...<truncated>"
    else
      body
    end
  end
end
