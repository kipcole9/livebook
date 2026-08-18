defmodule LivebookWeb.PresentLive.Slides do
  # Maps a notebook to presentation slides.
  #
  # The mapping follows a "notes by default" model, inspired by tools
  # such as iA Presenter, where the notebook is the talk script and
  # slides are a projection of it:
  #
  #   * the notebook name becomes the cover slide and every section
  #     becomes a slide titled by the section name. A `<!-- slide -->`
  #     comment inside a markdown cell starts an extra slide within
  #     the section
  #
  #   * markdown body prose (paragraphs, quotes) becomes speaker notes.
  #     Headings, images, tables and bullet or numbered lists appear on
  #     the slide. A `<!-- show -->` comment promotes the next block onto
  #     the slide and `<!-- hide -->` demotes it to the notes. A list
  #     whose items are separated by blank lines stays a single block
  #
  #   * code cells are hidden by default and rich outputs (Kino widgets,
  #     images, markdown) are shown, following the intent of #475.
  #     `<!-- slide: code -->` shows the next code cell together with
  #     all of its outputs, `<!-- slide: output -->` shows all outputs
  #     while keeping the code hidden and `<!-- hide -->` hides the
  #     outputs altogether
  #
  # The comments are regular markdown, so they are invisible in rendered
  # markdown cells and survive the .livemd round-trip unchanged.

  alias Livebook.Notebook
  alias Livebook.Notebook.Cell

  @doc """
  Builds the slide list for the given notebook.

  Returns `{slides, outputs_mode}`, where `outputs_mode` maps the id of
  every referenced evaluable cell to `:rich`, `:all` or `:none`,
  describing which of its outputs should be rendered on the slide.
  """
  @spec build(Notebook.t()) :: {list(map()), %{String.t() => :rich | :all | :none}}
  def build(%Notebook{} = notebook) do
    cover = new_slide(:cover, notebook.name)

    {current, slides, outputs_mode, _flags} =
      for section <- notebook.sections,
          item <- [{:section, section} | section.cells],
          reduce: {cover, [], %{}, %{}} do
        {current, slides, outputs_mode, flags} ->
          apply_item(item, current, slides, outputs_mode, flags)
      end

    slides =
      [current | slides]
      |> Enum.reverse()
      |> Enum.map(&finish_slide/1)
      |> Enum.with_index()
      |> Enum.map(fn {slide, index} -> Map.put(slide, :index, index) end)

    {slides, outputs_mode}
  end

  defp apply_item({:section, section}, current, slides, outputs_mode, _flags) do
    {new_slide(:content, section.name), [current | slides], outputs_mode, %{}}
  end

  defp apply_item(%Cell.Markdown{} = cell, current, slides, outputs_mode, flags) do
    cell.source
    |> markdown_items()
    |> Enum.reduce({current, slides, outputs_mode, flags}, fn
      {:directive, :slide}, {current, slides, outputs_mode, _flags} ->
        {new_slide(:content, nil), [current | slides], outputs_mode, %{}}

      {:directive, directive}, {current, slides, outputs_mode, flags} ->
        {current, slides, outputs_mode, Map.put(flags, directive, true)}

      {:block, type, source}, {current, slides, outputs_mode, flags} ->
        visible? =
          cond do
            flags[:hide] -> false
            flags[:show] -> true
            type in [:heading, :image, :table, :list] -> true
            true -> false
          end

        current =
          if visible? do
            add_block(current, %{type: :markdown, source: source})
          else
            add_note(current, source)
          end

        {current, slides, outputs_mode, Map.drop(flags, [:show, :hide])}
    end)
  end

  defp apply_item(%struct{} = cell, current, slides, outputs_mode, flags)
       when struct in [Cell.Code, Cell.Smart] do
    {show_code?, mode} =
      cond do
        flags[:show_code] || flags[:show] -> {true, :all}
        flags[:show_output] -> {false, :all}
        flags[:hide] -> {false, :none}
        true -> {false, :rich}
      end

    current =
      if show_code? do
        language = if(struct == Cell.Code, do: cell.language, else: :elixir)
        source = "```#{language}\n#{cell.source}\n```"
        add_block(current, %{type: :markdown, source: source})
      else
        current
      end

    current =
      if mode == :none do
        current
      else
        add_block(current, %{type: :outputs, cell_id: cell.id})
      end

    {current, slides, Map.put(outputs_mode, cell.id, mode), %{}}
  end

  defp apply_item(_cell, current, slides, outputs_mode, flags) do
    {current, slides, outputs_mode, flags}
  end

  defp new_slide(kind, title) do
    %{kind: kind, title: title, blocks: [], notes: []}
  end

  defp add_block(slide, block), do: %{slide | blocks: [block | slide.blocks]}
  defp add_note(slide, source), do: %{slide | notes: [source | slide.notes]}

  defp finish_slide(slide) do
    %{
      slide
      | blocks: Enum.reverse(slide.blocks),
        notes: slide.notes |> Enum.reverse() |> Enum.join("\n\n")
    }
  end

  # Splits markdown source into presentation items: directives and
  # blank-line separated blocks classified as heading, image, table or
  # prose. Fenced code blocks are kept intact as prose blocks.

  @directives %{
    "slide" => :slide,
    "show" => :show,
    "hide" => :hide,
    "slide: code" => :show_code,
    "slide:code" => :show_code,
    "slide: output" => :show_output,
    "slide:output" => :show_output
  }

  defp markdown_items(source) do
    source
    |> String.split(["\r\n", "\n"])
    |> scan([], [])
    |> Enum.reverse()
  end

  defp scan([], block, items), do: flush(block, items)

  defp scan([line | rest], block, items) do
    trimmed = String.trim(line)

    cond do
      fence_marker(line) ->
        marker = fence_marker(line)
        {fence_lines, rest} = take_fence(rest, marker, [line])
        scan(rest, [], flush_fence(fence_lines, flush(block, items)))

      directive(trimmed) ->
        scan(rest, [], [{:directive, directive(trimmed)} | flush(block, items)])

      comment?(trimmed) ->
        scan(rest, block, flush(block, items))

      trimmed == "" ->
        if list_continues?(block, rest) do
          scan(rest, [line | block], items)
        else
          scan(rest, [], flush(block, items))
        end

      true ->
        scan(rest, [line | block], items)
    end
  end

  defp flush([], items), do: items

  defp flush(block_lines, items) do
    source = block_lines |> Enum.reverse() |> Enum.join("\n") |> String.trim_trailing()

    if source == "" do
      items
    else
      [{:block, block_type(source), source} | items]
    end
  end

  defp flush_fence(fence_lines, items) do
    source = fence_lines |> Enum.reverse() |> Enum.join("\n")
    [{:block, :prose, source} | items]
  end

  defp block_type(source) do
    first_line = source |> String.split("\n", parts: 2) |> hd() |> String.trim_leading()

    cond do
      String.match?(source, ~r/\A\s*(!\[[^\]]*\]\([^)]*\)\s*)+\z/) -> :image
      String.starts_with?(first_line, "|") -> :table
      String.starts_with?(first_line, "#") -> :heading
      list_marker(first_line) -> :list
      true -> :prose
    end
  end

  # A blank line does not end a list block while the list continues after
  # it, so that loose lists (items separated by blank lines) stay in a
  # single block and can be promoted as a whole.

  defp list_continues?([], _rest), do: false

  defp list_continues?(block, rest) do
    case block |> List.last() |> list_marker() do
      nil -> false
      marker -> rest |> Enum.drop_while(&(String.trim(&1) == "")) |> resumes_list?(marker)
    end
  end

  defp resumes_list?([], _marker), do: false

  defp resumes_list?([line | _rest], marker) do
    trimmed = String.trim(line)

    cond do
      directive(trimmed) -> false
      comment?(trimmed) -> false
      fence_marker(line) -> false
      indented?(line) -> true
      true -> list_marker(line) == marker
    end
  end

  defp list_marker(line) do
    cond do
      String.match?(line, ~r/^\s*[-*+]\s+/) -> :bullet
      String.match?(line, ~r/^\s*\d+[.)]\s+/) -> :ordered
      true -> nil
    end
  end

  defp indented?(line), do: String.match?(line, ~r/^(\t| {2,})\S/)

  defp fence_marker(line) do
    case Regex.run(~r/^(`{3,})\w*\s*$/, String.trim(line)) do
      [_, marker] -> marker
      nil -> nil
    end
  end

  defp take_fence([], _marker, acc), do: {acc, []}

  defp take_fence([line | rest], marker, acc) do
    trimmed = String.trim(line)

    if String.starts_with?(trimmed, marker) and String.trim_leading(trimmed, "`") == "" do
      {[line | acc], rest}
    else
      take_fence(rest, marker, [line | acc])
    end
  end

  defp directive(line) do
    case Regex.run(~r/^<!--\s*(.+?)\s*-->$/, line) do
      [_, text] -> @directives[text]
      nil -> nil
    end
  end

  defp comment?(line) do
    String.starts_with?(line, "<!--") and String.ends_with?(line, "-->")
  end
end
