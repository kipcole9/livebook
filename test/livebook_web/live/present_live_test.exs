defmodule LivebookWeb.PresentLiveTest do
  use LivebookWeb.ConnCase, async: true

  import Livebook.SessionHelpers
  import Phoenix.LiveViewTest

  alias Livebook.{Sessions, Session, Notebook}

  setup do
    notebook = %{
      Notebook.new()
      | name: "My talk",
        sections: [
          %{
            Notebook.Section.new()
            | name: "Introduction",
              cells: [
                %{
                  Notebook.Cell.new(:markdown)
                  | source: """
                    Some speaker script prose.

                    <!-- show -->

                    * promoted bullet
                    """
                },
                %{Notebook.Cell.new(:code) | source: "IO.puts(\"secret mechanism\")"}
              ]
          },
          %{Notebook.Section.new() | name: "Second section"}
        ]
    }

    {:ok, session} = Sessions.create_session(notebook: notebook)

    on_exit(fn ->
      Session.close(session.pid)
    end)

    %{session: session}
  end

  test "disconnected and connected render", %{conn: conn, session: session} do
    {:ok, view, disconnected_html} = live(conn, ~p"/sessions/#{session.id}/present")
    assert disconnected_html =~ "My talk"
    assert render(view) =~ "My talk"
  end

  test "shows the slide counter for all slides", %{conn: conn, session: session} do
    {:ok, view, _} = live(conn, ~p"/sessions/#{session.id}/present")
    assert render(view) =~ "1 / 3"
  end

  test "promoted content is on the slide, code is not", %{conn: conn, session: session} do
    {:ok, view, _} = live(conn, ~p"/sessions/#{session.id}/present")

    content = render(view)
    assert content =~ "promoted bullet"
    refute content =~ "secret mechanism"
  end

  test "navigates slides with keyboard events", %{conn: conn, session: session} do
    {:ok, view, _} = live(conn, ~p"/sessions/#{session.id}/present")

    view |> element("#presentation") |> render_hook("keydown", %{"key" => "ArrowRight"})
    assert render(view) =~ "2 / 3"

    view |> element("#presentation") |> render_hook("keydown", %{"key" => "End"})
    assert render(view) =~ "3 / 3"

    view |> element("#presentation") |> render_hook("keydown", %{"key" => "ArrowRight"})
    assert render(view) =~ "3 / 3"

    view |> element("#presentation") |> render_hook("keydown", %{"key" => "Home"})
    assert render(view) =~ "1 / 3"
  end

  test "navigates slides with the toolbar buttons", %{conn: conn, session: session} do
    {:ok, view, _} = live(conn, ~p"/sessions/#{session.id}/present")

    view |> element("button[phx-click=next_slide]") |> render_click()
    assert render(view) =~ "2 / 3"

    view |> element("button[phx-click=prev_slide]") |> render_click()
    assert render(view) =~ "1 / 3"
  end

  test "toggles speaker notes", %{conn: conn, session: session} do
    {:ok, view, _} = live(conn, ~p"/sessions/#{session.id}/present")

    view |> element("#presentation") |> render_hook("keydown", %{"key" => "ArrowRight"})
    refute render(view) =~ "speaker script prose"

    view |> element("#presentation") |> render_hook("keydown", %{"key" => "n"})
    assert render(view) =~ "speaker script prose"
  end

  test "escape navigates back to the session", %{conn: conn, session: session} do
    {:ok, view, _} = live(conn, ~p"/sessions/#{session.id}/present")

    view |> element("#presentation") |> render_hook("keydown", %{"key" => "Escape"})
    assert_redirect(view, "/sessions/#{session.id}")
  end

  test "reflects notebook changes live", %{conn: conn, session: session} do
    {:ok, view, _} = live(conn, ~p"/sessions/#{session.id}/present")

    Session.set_notebook_name(session.pid, "Renamed talk")
    wait_for_session_update(session.pid)

    assert render(view) =~ "Renamed talk"
  end

  test "redirects when the session does not exist", %{conn: conn} do
    assert {:error, {:live_redirect, %{to: "/"}}} =
             live(conn, ~p"/sessions/nonexistent/present")
  end
end
