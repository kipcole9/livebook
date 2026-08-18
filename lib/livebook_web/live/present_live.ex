defmodule LivebookWeb.PresentLive do
  use LivebookWeb, :live_view

  # Renders a session notebook as a slide presentation.
  #
  # The view registers as a regular session client, so it always shows
  # the notebook's current content and live cell outputs, including
  # interactive Kino widgets, while the session view can keep driving
  # evaluation. See `LivebookWeb.PresentLive.Slides` for how notebook
  # content maps to slides.

  alias Livebook.Session
  alias Livebook.Notebook
  alias Livebook.Notebook.Cell
  alias LivebookWeb.PresentLive.Slides

  @impl true
  def mount(%{"id" => session_id}, _session, socket) do
    case Livebook.Sessions.fetch_session(session_id) do
      {:ok, %{pid: session_pid}} ->
        {data, client_id} =
          if connected?(socket) do
            {data, client_id} =
              Session.register_client(session_pid, self(), socket.assigns.current_user)

            Session.subscribe(session_id)

            {data, client_id}
          else
            data = Session.get_data(session_pid)
            {data, nil}
          end

        session = Session.get_by_pid(session_pid)

        {:ok,
         socket
         |> assign(
           session: session,
           client_id: client_id,
           current_slide: 0,
           show_notes: false,
           page_title: "#{data.notebook.name} - Slides",
           allowed_uri_schemes: Livebook.Config.allowed_uri_schemes(),
           data_view: data_to_view(data)
         )
         |> assign_private(data: data)
         |> prune_outputs()}

      {:error, _reason} ->
        {:ok,
         socket
         |> put_flash(:error, "Session does not exist")
         |> push_navigate(to: ~p"/")}
    end
  end

  # Puts the given assigns in `socket.private`, to ensure they are not
  # used for rendering.
  defp assign_private(socket, assigns) do
    Enum.reduce(assigns, socket, fn {key, value}, socket ->
      put_in(socket.private[key], value)
    end)
  end

  @impl true
  def render(assigns) do
    assigns =
      assigns
      |> assign(:logo_src, current_logo_src(assigns))
      |> assign(:cover_info, current_cover_info(assigns))

    ~H"""
    <Layouts.app confirm_state={@confirm_state} flash={@flash}>
      <div
        class="grow overflow-hidden relative bg-white"
        id="presentation"
        phx-hook="Presentation"
        data-el-notebook
      >
        <div class="h-full" data-el-notebook-content>
          <div data-el-js-view-iframes phx-update="ignore" id="js-view-iframes"></div>
          <div
            :for={slide <- @data_view.slides}
            :if={@data_view.slides != []}
            class={[
              "h-full flex-col px-[8vw] py-[6vh] overflow-y-auto",
              if(slide.index == @current_slide, do: "flex", else: "hidden"),
              slide.blocks == [] && "justify-center text-center"
            ]}
            id={"slide-#{slide.index}"}
          >
            <h1
              :if={slide.title}
              class={[
                "font-semibold text-gray-800 mb-[3vh]",
                if(slide.kind == :cover, do: "text-6xl", else: "text-5xl")
              ]}
            >
              {slide.title}
            </h1>
            <div class="flex flex-col gap-4 text-xl">
              <.slide_block
                :for={{block, idx} <- Enum.with_index(slide.blocks)}
                block={block}
                id={"slide-#{slide.index}-block-#{idx}"}
                session={@session}
                client_id={@client_id}
                cell_views={@data_view.cell_views}
                allowed_uri_schemes={@allowed_uri_schemes}
              />
            </div>
          </div>
        </div>
        <div
          :if={@cover_info != []}
          class="absolute left-[8vw] bottom-[6vh] flex flex-col gap-0.5 text-left leading-snug"
        >
          <span
            :for={{key, value} <- @cover_info}
            class={[
              if(key == :author,
                do: "mb-1 text-2xl font-medium text-gray-700",
                else: "text-lg text-gray-500"
              )
            ]}
          >
            {value}
          </span>
        </div>
        <img
          :if={@logo_src}
          src={@logo_src}
          alt=""
          class="absolute top-[4vh] right-[4vw] h-[6vh] max-w-[20vw] object-contain pointer-events-none"
        />
        <div
          :if={@show_notes}
          class="absolute inset-x-0 bottom-0 max-h-[40vh] overflow-y-auto border-t border-gray-200 bg-gray-50 px-[8vw] py-4"
        >
          <.markdown
            id={"slide-notes-#{@current_slide}"}
            source={current_notes(assigns)}
            empty_text="No speaker notes for this slide."
            session={@session}
            allowed_uri_schemes={@allowed_uri_schemes}
          />
        </div>
        <div class="absolute right-3 bottom-3 flex items-center gap-1 text-gray-400 opacity-25 hover:opacity-100 focus-within:opacity-100 transition-opacity">
          <span class="text-sm mr-2">
            {@current_slide + 1} / {@data_view.slide_count}
          </span>
          <span class="tooltip top" data-tooltip="Previous slide (←)">
            <.icon_button phx-click="prev_slide" aria-label="previous slide">
              <.remix_icon icon="arrow-left-s-line" />
            </.icon_button>
          </span>
          <span class="tooltip top" data-tooltip="Next slide (→)">
            <.icon_button phx-click="next_slide" aria-label="next slide">
              <.remix_icon icon="arrow-right-s-line" />
            </.icon_button>
          </span>
          <span class="tooltip top" data-tooltip="Speaker notes (n)">
            <.icon_button phx-click="toggle_notes" aria-label="toggle speaker notes">
              <.remix_icon icon="sticky-note-line" />
            </.icon_button>
          </span>
          <span class="tooltip top" data-tooltip="Fullscreen (f)">
            <.icon_button data-el-fullscreen aria-label="toggle fullscreen">
              <.remix_icon icon="fullscreen-line" />
            </.icon_button>
          </span>
          <span class="tooltip top" data-tooltip="Back to notebook (Esc)">
            <.icon_button
              aria-label="back to notebook"
              phx-click={JS.navigate(~p"/sessions/#{@session.id}")}
            >
              <.remix_icon icon="close-line" />
            </.icon_button>
          </span>
        </div>
      </div>
    </Layouts.app>
    """
  end

  defp slide_block(%{block: %{type: :markdown}} = assigns) do
    ~H"""
    <.markdown
      id={@id}
      source={@block.source}
      session={@session}
      allowed_uri_schemes={@allowed_uri_schemes}
    />
    """
  end

  defp slide_block(%{block: %{type: :outputs}} = assigns) do
    ~H"""
    <.live_component
      :if={@cell_views[@block.cell_id]}
      module={LivebookWeb.AppSessionLive.CellOutputsComponent}
      id={"#{@id}-outputs-#{@block.cell_id}"}
      cell_view={@cell_views[@block.cell_id]}
      session={@session}
      client_id={@client_id}
    />
    """
  end

  attr :id, :string, required: true
  attr :source, :string, required: true
  attr :session, :map, required: true
  attr :allowed_uri_schemes, :list, required: true
  attr :empty_text, :string, default: nil

  defp markdown(assigns) do
    ~H"""
    <div
      :if={@source != "" or @empty_text}
      id={@id}
      phx-hook="MarkdownRenderer"
      data-p-base-path={hook_prop(~p"/sessions/#{@session.id}")}
      data-p-allowed-uri-schemes={hook_prop(@allowed_uri_schemes)}
    >
      <div data-template class="hidden" phx-no-format>{if(@source == "", do: @empty_text, else: @source)}</div>
      <div data-content class="markdown" id={"#{@id}-content"} phx-update="ignore"></div>
    </div>
    """
  end

  @cover_info_order [:author, :byline, :event, :date]

  defp current_cover_info(%{data_view: data_view, current_slide: current_slide}) do
    case Enum.at(data_view.slides, current_slide) do
      %{kind: :cover, cover_info: cover_info} ->
        for key <- @cover_info_order, value = cover_info[key], do: {key, value}

      _other ->
        []
    end
  end

  defp current_logo_src(%{data_view: data_view, current_slide: current_slide, session: session}) do
    case Enum.at(data_view.slides, current_slide) do
      %{logo: "files/" <> name} -> ~p"/sessions/#{session.id}/files/#{name}"
      %{logo: "http" <> _rest = url} -> url
      _other -> nil
    end
  end

  defp current_notes(%{data_view: data_view, current_slide: current_slide}) do
    case Enum.at(data_view.slides, current_slide) do
      %{notes: notes} -> notes
      nil -> ""
    end
  end

  @impl true
  def handle_event("keydown", %{"key" => key}, socket) do
    case key do
      "ArrowRight" ->
        {:noreply, go_to_slide(socket, socket.assigns.current_slide + 1)}

      " " ->
        {:noreply, go_to_slide(socket, socket.assigns.current_slide + 1)}

      "PageDown" ->
        {:noreply, go_to_slide(socket, socket.assigns.current_slide + 1)}

      "ArrowLeft" ->
        {:noreply, go_to_slide(socket, socket.assigns.current_slide - 1)}

      "PageUp" ->
        {:noreply, go_to_slide(socket, socket.assigns.current_slide - 1)}

      "Home" ->
        {:noreply, go_to_slide(socket, 0)}

      "End" ->
        {:noreply, go_to_slide(socket, socket.assigns.data_view.slide_count - 1)}

      "n" ->
        {:noreply, update(socket, :show_notes, &not/1)}

      "Escape" ->
        {:noreply, push_navigate(socket, to: ~p"/sessions/#{socket.assigns.session.id}")}

      _other ->
        {:noreply, socket}
    end
  end

  def handle_event("next_slide", %{}, socket) do
    {:noreply, go_to_slide(socket, socket.assigns.current_slide + 1)}
  end

  def handle_event("prev_slide", %{}, socket) do
    {:noreply, go_to_slide(socket, socket.assigns.current_slide - 1)}
  end

  def handle_event("toggle_notes", %{}, socket) do
    {:noreply, update(socket, :show_notes, &not/1)}
  end

  defp go_to_slide(socket, index) do
    last_index = max(socket.assigns.data_view.slide_count - 1, 0)
    assign(socket, current_slide: index |> max(0) |> min(last_index))
  end

  @impl true
  def handle_call({:get_input_value, input_id}, _from, socket) do
    reply =
      case socket.private.data.input_infos do
        %{^input_id => %{value: value}} -> {:ok, socket.assigns.session.id, value}
        %{} -> :error
      end

    {:reply, reply, socket}
  end

  @impl true
  def handle_info({:operations, operations}, socket) do
    {:noreply, Enum.reduce(operations, socket, &handle_operation(&2, &1))}
  end

  def handle_info({:set_input_values, values, local}, socket) do
    if local do
      socket =
        Enum.reduce(values, socket, fn {input_id, value}, socket ->
          operation = {:set_input_value, socket.assigns.client_id, input_id, value}
          handle_operation(socket, operation)
        end)

      {:noreply, socket}
    else
      for {input_id, value} <- values do
        Session.set_input_value(socket.assigns.session.pid, input_id, value)
      end

      {:noreply, socket}
    end
  end

  def handle_info(:session_closed, socket) do
    {:noreply,
     socket
     |> put_flash(:info, "Session has been closed")
     |> push_navigate(to: ~p"/")}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  defp handle_operation(socket, operation) do
    case Session.Data.apply_operation(socket.private.data, operation) do
      {:ok, data, _actions} ->
        socket
        |> assign_private(data: data)
        |> assign(
          data_view:
            update_data_view(socket.assigns.data_view, socket.private.data, data, operation)
        )
        |> then(&go_to_slide(&1, &1.assigns.current_slide))
        |> after_operation(operation)

      :error ->
        socket
    end
  end

  defp after_operation(socket, {:add_cell_evaluation_output, _client_id, _cell_id, _output}) do
    prune_outputs(socket)
  end

  defp after_operation(
         socket,
         {:add_cell_evaluation_response, _client_id, _cell_id, _output, _metadata}
       ) do
    prune_outputs(socket)
  end

  defp after_operation(socket, _operation), do: socket

  defp update_data_view(data_view, prev_data, data, operation) do
    case operation do
      # See LivebookWeb.SessionLive for more details
      {:add_cell_evaluation_output, _client_id, cell_id, output} ->
        case LivebookWeb.SessionLive.send_output_update(prev_data, data, cell_id, output) do
          :ok -> data_view
          :continue -> data_to_view(data)
        end

      _ ->
        data_to_view(data)
    end
  end

  defp prune_outputs(%{private: %{data: data}} = socket) do
    assign_private(
      socket,
      data: update_in(data.notebook, &Notebook.prune_cell_outputs/1)
    )
  end

  defp data_to_view(data) do
    {slides, outputs_mode} = Slides.build(data.notebook)
    changed_input_ids = Session.Data.changed_input_ids(data)

    cell_views =
      for {cell, _section} <- Notebook.evaluable_cells_with_section(data.notebook),
          mode = outputs_mode[cell.id],
          mode not in [nil, :none],
          into: %{} do
        {cell.id,
         %{
           id: cell.id,
           input_views: input_views_for_cell(cell, data, changed_input_ids),
           outputs: filter_outputs(cell.outputs, mode),
           outputs_batch_number: data.cell_infos[cell.id].eval.outputs_batch_number,
           output_size: cell.output_size
         }}
      end

    %{
      notebook_name: data.notebook.name,
      slides: slides,
      slide_count: length(slides),
      cell_views: cell_views
    }
  end

  defp input_views_for_cell(cell, data, changed_input_ids) do
    input_ids =
      for output <- cell.outputs,
          input <- Cell.find_inputs_in_output(output),
          do: input.id

    data.input_infos
    |> Map.take(input_ids)
    |> Map.new(fn {input_id, %{value: value}} ->
      {input_id, %{value: value, changed: MapSet.member?(changed_input_ids, input_id)}}
    end)
  end

  # Output filtering matching LivebookWeb.AppSessionLive, where :rich
  # keeps only outputs meant for the reader, skipping terminal texts.

  defp filter_outputs(outputs, :all), do: outputs
  defp filter_outputs(outputs, :rich), do: rich_outputs(outputs)

  defp rich_outputs(outputs) do
    for output <- outputs, output = filter_output(output), do: output
  end

  defp filter_output({idx, output})
       when output.type in [:plain_text, :markdown, :image, :js, :control, :input],
       do: {idx, output}

  defp filter_output({idx, %{type: :tabs} = output}) do
    outputs_with_labels =
      for {output, label} <- Enum.zip(output.outputs, output.labels),
          output = filter_output(output),
          do: {output, label}

    {outputs, labels} = Enum.unzip(outputs_with_labels)

    {idx, %{output | outputs: outputs, labels: labels}}
  end

  defp filter_output({idx, %{type: :grid} = output}) do
    outputs = rich_outputs(output.outputs)

    if outputs != [] do
      {idx, %{output | outputs: outputs}}
    end
  end

  defp filter_output({idx, %{type: :frame} = output}) do
    outputs = rich_outputs(output.outputs)
    {idx, %{output | outputs: outputs}}
  end

  defp filter_output({idx, %{type: :error, context: {:interrupt, _, _}} = output}),
    do: {idx, output}

  defp filter_output(_output), do: nil
end
