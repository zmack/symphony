---
name: jira
description: |
  Use Symphony's `jira_rest` client tool for Jira Cloud REST API
  operations such as issue queries, comments, and state transitions.
---

# Jira REST API

Use this skill for Jira Cloud REST API work during Symphony app-server sessions.

## Primary tool

Use the `jira_rest` client tool exposed by Symphony's app-server session.
It reuses Symphony's configured Jira auth for the session.

Tool input:

```json
{
  "method": "GET",
  "path": "/rest/api/3/issue/PROJ-123",
  "body": null
}
```

Tool behavior:

- Send one REST request per tool call.
- Check the HTTP status code — 2xx indicates success.
- Keep requests narrowly scoped; ask only for the fields you need via `fields` query parameters.

## Common endpoints

### Get an issue

```json
{
  "method": "GET",
  "path": "/rest/api/3/issue/PROJ-123?fields=summary,status,assignee,description"
}
```

### Search issues with JQL

```json
{
  "method": "POST",
  "path": "/rest/api/3/search",
  "body": {
    "jql": "project = PROJ AND status = 'In Progress'",
    "maxResults": 10,
    "fields": ["summary", "status", "assignee"]
  }
}
```

### Create a comment

Comments use Atlassian Document Format (ADF):

```json
{
  "method": "POST",
  "path": "/rest/api/3/issue/PROJ-123/comment",
  "body": {
    "body": {
      "type": "doc",
      "version": 1,
      "content": [
        {
          "type": "paragraph",
          "content": [
            {
              "type": "text",
              "text": "Your comment text here"
            }
          ]
        }
      ]
    }
  }
}
```

### Transition an issue (change state)

State changes in Jira require a two-step process:

1. Get available transitions:

```json
{
  "method": "GET",
  "path": "/rest/api/3/issue/PROJ-123/transitions"
}
```

2. Execute the transition using the `id` from step 1:

```json
{
  "method": "POST",
  "path": "/rest/api/3/issue/PROJ-123/transitions",
  "body": {
    "transition": {
      "id": "31"
    }
  }
}
```

### Get project details

```json
{
  "method": "GET",
  "path": "/rest/api/3/project/PROJ"
}
```

### Get issue link types

```json
{
  "method": "GET",
  "path": "/rest/api/3/issueLinkType"
}
```

## Atlassian Document Format (ADF)

Jira uses ADF for rich text fields like descriptions and comments. A minimal ADF document:

```json
{
  "type": "doc",
  "version": 1,
  "content": [
    {
      "type": "paragraph",
      "content": [
        {"type": "text", "text": "Plain text"},
        {"type": "text", "text": "bold text", "marks": [{"type": "strong"}]}
      ]
    },
    {
      "type": "codeBlock",
      "attrs": {"language": "python"},
      "content": [
        {"type": "text", "text": "print('hello')"}
      ]
    }
  ]
}
```

## Usage rules

- Use `jira_rest` for issue queries, comment creation, state transitions, and ad-hoc Jira API requests.
- For state transitions, always fetch available transitions first — Jira workflows vary by project.
- Comments and descriptions must use ADF format, not plain text.
- Do not introduce new raw-token shell helpers for Jira API access.
