defmodule LivebookWeb.PresentLive.SlidesTest do
  use ExUnit.Case, async: true

  alias Livebook.Notebook
  alias LivebookWeb.PresentLive.Slides

  defp notebook(sections) do
    sections =
      for {name, cells} <- sections do
        %{Notebook.Section.new() | name: name, cells: cells}
      end

    %{Notebook.new() | name: "My talk", sections: sections}
  end

  defp markdown_cell(source), do: %{Notebook.Cell.new(:markdown) | source: source}
  defp code_cell(source), do: %{Notebook.Cell.new(:code) | source: source}

  test "builds a cover slide and one slide per section" do
    {slides, _outputs_mode} =
      Slides.build(notebook([{"One", []}, {"Two", []}]))

    assert [
             %{kind: :cover, title: "My talk", index: 0},
             %{kind: :content, title: "One", index: 1},
             %{kind: :content, title: "Two", index: 2}
           ] = slides
  end

  test "markdown prose becomes speaker notes" do
    {slides, _outputs_mode} =
      Slides.build(notebook([{"One", [markdown_cell("Just some speaker script.")]}]))

    assert [_cover, %{blocks: [], notes: "Just some speaker script."}] = slides
  end

  test "headings, images and tables are visible on the slide" do
    source = """
    ### A point

    ![img](image.png)

    | a | b |
    |---|---|
    """

    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell(source)]}]))

    assert [_cover, %{blocks: [heading, image, table], notes: ""}] = slides
    assert heading == %{type: :markdown, source: "### A point"}
    assert image.source =~ "![img]"
    assert table.source =~ "| a | b |"
  end

  test "bullet and numbered lists are visible on the slide" do
    source = """
    * one
    * two

    1. first
    2. second
    """

    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell(source)]}]))

    assert [_cover, %{blocks: [bullets, numbers], notes: ""}] = slides
    assert bullets.source == "* one\n* two"
    assert numbers.source == "1. first\n2. second"
  end

  test "a loose list stays in a single block" do
    source = """
    * one

    * two

      continuation of two

    * three
    """

    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell(source)]}]))

    assert [_cover, %{blocks: [list], notes: ""}] = slides
    assert list.source == "* one\n\n* two\n\n  continuation of two\n\n* three"
  end

  test "a paragraph after a blank line ends the list block" do
    source = """
    * one
    * two

    Trailing script.
    """

    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell(source)]}]))

    assert [_cover, %{blocks: [list], notes: "Trailing script."}] = slides
    assert list.source == "* one\n* two"
  end

  test "hide demotes a list to the speaker notes" do
    source = """
    <!-- hide -->

    * private reminder

    * another one
    """

    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell(source)]}]))

    assert [_cover, %{blocks: [], notes: notes}] = slides
    assert notes == "* private reminder\n\n* another one"
  end

  test "show promotes the next block and hide demotes it" do
    source = """
    <!-- show -->

    Promoted prose.

    <!-- hide -->

    ![hidden](image.png)
    """

    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell(source)]}]))

    assert [_cover, %{blocks: [%{source: "Promoted prose."}], notes: notes}] = slides
    assert notes =~ "![hidden]"
  end

  test "a slide comment starts a new slide within the section" do
    source = """
    ### First

    <!-- slide -->

    ### Second
    """

    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell(source)]}]))

    assert [
             _cover,
             %{title: "One", blocks: [%{source: "### First"}]},
             %{title: nil, blocks: [%{source: "### Second"}]}
           ] = slides
  end

  test "code cells are hidden with rich outputs by default" do
    cell = code_cell("1 + 1")
    {slides, outputs_mode} = Slides.build(notebook([{"One", [cell]}]))

    assert [_cover, %{blocks: [%{type: :outputs, cell_id: cell_id}]}] = slides
    assert cell_id == cell.id
    assert outputs_mode == %{cell.id => :rich}
  end

  test "slide: code shows the code with all outputs" do
    cell = code_cell("1 + 1")

    {slides, outputs_mode} =
      Slides.build(notebook([{"One", [markdown_cell("<!-- slide: code -->"), cell]}]))

    assert [_cover, %{blocks: [code_block, %{type: :outputs}]}] = slides
    assert code_block.source == "```elixir\n1 + 1\n```"
    assert outputs_mode == %{cell.id => :all}
  end

  test "slide: output shows all outputs without the code" do
    cell = code_cell("1 + 1")

    {slides, outputs_mode} =
      Slides.build(notebook([{"One", [markdown_cell("<!-- slide: output -->"), cell]}]))

    assert [_cover, %{blocks: [%{type: :outputs}]}] = slides
    assert outputs_mode == %{cell.id => :all}
  end

  test "hide suppresses outputs of the next code cell" do
    cell = code_cell("Mix.install([])")

    {slides, outputs_mode} =
      Slides.build(notebook([{"One", [markdown_cell("<!-- hide -->"), cell]}]))

    assert [_cover, %{blocks: []}] = slides
    assert outputs_mode == %{cell.id => :none}
  end

  test "directive flags apply only to the next block" do
    source = """
    <!-- show -->

    promoted

    not promoted
    """

    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell(source)]}]))

    assert [_cover, %{blocks: [%{source: "promoted"}], notes: "not promoted"}] = slides
  end

  test "fenced blocks in markdown cells stay intact and default to notes" do
    source = """
    ```text
    ### not a heading
    ```
    """

    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell(source)]}]))

    assert [_cover, %{blocks: [], notes: notes}] = slides
    assert notes =~ "```text"
  end

  test "a logo directive applies to the whole deck, including earlier slides" do
    source = """
    <!-- slide: logo files/logo.png -->

    ### A point
    """

    {slides, _outputs_mode} =
      Slides.build(notebook([{"One", [markdown_cell(source)]}, {"Two", []}]))

    assert [cover, one, two] = slides
    assert cover.logo == "files/logo.png"
    assert one.logo == "files/logo.png"
    assert two.logo == "files/logo.png"
  end

  test "a later logo directive only affects the slides that follow it" do
    source = """
    <!-- slide: logo files/first.png -->
    """

    later = """
    <!-- slide: logo files/second.png -->
    """

    {slides, _outputs_mode} =
      Slides.build(
        notebook([
          {"One", [markdown_cell(source)]},
          {"Two", [markdown_cell(later)]},
          {"Three", []}
        ])
      )

    assert [cover, one, two, three] = slides
    assert cover.logo == "files/first.png"
    assert one.logo == "files/first.png"
    assert two.logo == "files/second.png"
    assert three.logo == "files/second.png"
  end

  test "logo none drops the logo from the following slides" do
    {slides, _outputs_mode} =
      Slides.build(
        notebook([
          {"One", [markdown_cell("<!-- slide: logo files/logo.png -->")]},
          {"Two", [markdown_cell("<!-- slide: logo none -->")]}
        ])
      )

    assert [cover, one, two] = slides
    assert cover.logo == "files/logo.png"
    assert one.logo == "files/logo.png"
    assert two.logo == nil
  end

  test "an http url is accepted as a logo and anything else is ignored" do
    {slides, _outputs_mode} =
      Slides.build(
        notebook([{"One", [markdown_cell("<!-- slide: logo https://ex.com/l.png -->")]}])
      )

    assert [_cover, %{logo: "https://ex.com/l.png"}] = slides

    for bad <- ["../secret.png", "files/nested/logo.png", "javascript:alert(1)"] do
      {slides, _outputs_mode} =
        Slides.build(notebook([{"One", [markdown_cell("<!-- slide: logo #{bad} -->")]}]))

      assert [_cover, %{logo: nil}] = slides
    end
  end

  test "notebooks without a logo directive carry no logo" do
    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell("### A point")]}]))

    assert Enum.all?(slides, &is_nil(&1.logo))
  end

  test "cover directives are collected onto the title slide" do
    source = """
    <!-- slide: author Kip Cole -->
    <!-- slide: byline Maintainer of ex_cldr -->
    <!-- slide: event ElixirConf AU 2026 -->
    <!-- slide: date 14 September 2026 -->
    """

    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell(source)]}]))

    assert [cover, one] = slides

    assert cover.cover_info == %{
             author: "Kip Cole",
             byline: "Maintainer of ex_cldr",
             event: "ElixirConf AU 2026",
             date: "14 September 2026"
           }

    assert one.cover_info == %{}
  end

  test "cover directives are all optional" do
    {slides, _outputs_mode} =
      Slides.build(notebook([{"One", [markdown_cell("<!-- slide: author Kip Cole -->")]}]))

    assert [%{cover_info: %{author: "Kip Cole"}}, _one] = slides
  end

  test "cover directives are collected from any section" do
    {slides, _outputs_mode} =
      Slides.build(
        notebook([
          {"One", [markdown_cell("<!-- slide: author Kip Cole -->")]},
          {"Two", [markdown_cell("<!-- slide: event ElixirConf AU 2026 -->")]}
        ])
      )

    assert [%{cover_info: cover_info} | _rest] = slides
    assert cover_info == %{author: "Kip Cole", event: "ElixirConf AU 2026"}
  end

  test "cover directives do not leave content on the slide or in the notes" do
    {slides, _outputs_mode} =
      Slides.build(notebook([{"One", [markdown_cell("<!-- slide: author Kip Cole -->")]}]))

    assert [_cover, %{blocks: [], notes: ""}] = slides
  end

  test "an unknown cover directive is ignored" do
    {slides, _outputs_mode} =
      Slides.build(notebook([{"One", [markdown_cell("<!-- slide: sponsor Someone -->")]}]))

    assert [%{cover_info: %{}}, _one] = slides
  end

  test "a notebook without cover directives has no cover info" do
    {slides, _outputs_mode} = Slides.build(notebook([{"One", [markdown_cell("### A point")]}]))

    assert [%{cover_info: %{}}, _one] = slides
  end

  test "an empty notebook still yields a cover slide" do
    {slides, outputs_mode} = Slides.build(%{Notebook.new() | name: "Empty"})

    assert [%{kind: :cover, title: "Empty", blocks: [], index: 0}] = slides
    assert outputs_mode == %{}
  end
end
