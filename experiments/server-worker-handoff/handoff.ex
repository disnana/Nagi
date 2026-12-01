defmodule Handoff do
  # The test listener owns TCP. This GenServer owns both worker ports and every
  # admitted request's routing decision, irrespective of later worker changes.
  use GenServer

  def start_link({path, version}), do: GenServer.start_link(__MODULE__, {path, version})

  def switch(router, path, version), do: GenServer.call(router, {:switch, path, version})
  def release(router, id), do: GenServer.call(router, {:release, id})

  def serve(listener, router) do
    {:ok, socket} = :gen_tcp.accept(listener)
    :ok = :inet.setopts(socket, active: :once)
    connection(socket, router)
  end

  defp connection(socket, router) do
    receive do
      {:tcp, ^socket, line} ->
        case String.split(String.trim_trailing(line, "\n"), " ", parts: 3) do
          [kind, id, payload] when kind in ["echo", "hold"] and id != "" ->
            GenServer.cast(router, {:request, self(), kind, id, payload})
            :ok = :inet.setopts(socket, active: :once)
            connection(socket, router)

          _ ->
            :gen_tcp.close(socket)
        end

      {:response, line} ->
        if :gen_tcp.send(socket, [line, "\n"]) == :ok, do: connection(socket, router)

      {:tcp_closed, ^socket} ->
        :ok

      {:tcp_error, ^socket, _reason} ->
        :gen_tcp.close(socket)
    end
  end

  @impl true
  def init({path, version}) do
    Process.flag(:trap_exit, true)

    case launch(path, version) do
      {:ok, port} -> {:ok, %{active: port, draining: nil, pending: %{}}}
      {:error, reason} -> {:stop, reason}
    end
  end

  @impl true
  def handle_call({:switch, path, version}, _from, %{draining: nil} = state) do
    case launch(path, version) do
      {:ok, port} ->
        {:reply, :ok, retire_if_idle(%{state | active: port, draining: state.active})}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:switch, _, _}, _from, state),
    do: {:reply, {:error, :still_draining}, state}

  def handle_call({:release, id}, _from, state) do
    result =
      case Map.fetch(state.pending, id) do
        {:ok, {port, _client}} -> command(port, ["release ", id, "\n"])
        :error -> {:error, :unknown_request}
      end

    {:reply, result, state}
  end

  @impl true
  def handle_cast({:request, client, kind, id, payload}, state) do
    cond do
      Map.has_key?(state.pending, id) ->
        send(client, {:response, "error #{id} duplicate"})
        {:noreply, state}

      command(state.active, ["run ", id, " ", kind, " ", payload, "\n"]) == :ok ->
        {:noreply, put_in(state.pending[id], {state.active, client})}

      true ->
        send(client, {:response, "error #{id} worker_unavailable"})
        {:noreply, state}
    end
  end

  @impl true
  def handle_info({port, {:data, {:eol, line}}}, state) do
    [kind, id | _] = String.split(line, " ", parts: 4)

    case Map.get(state.pending, id) do
      {^port, client} when kind == "reply" ->
        send(client, {:response, line})
        {:noreply, retire_if_idle(%{state | pending: Map.delete(state.pending, id)})}

      {^port, client} when kind == "started" ->
        send(client, {:response, line})
        {:noreply, state}

      _ ->
        {:noreply, state}
    end
  end

  def handle_info({port, {:exit_status, _}}, state), do: {:noreply, forget_worker(state, port)}

  def handle_info({:EXIT, port, _reason}, state) when is_port(port),
    do: {:noreply, forget_worker(state, port)}

  defp launch(path, version) do
    port =
      Port.open({:spawn_executable, path}, [
        :binary,
        :exit_status,
        {:line, 4096}
      ])

    ready = "ready " <> version

    receive do
      {^port, {:data, {:eol, ^ready}}} ->
        {:ok, port}

      {^port, {:data, _}} ->
        close(port)
        {:error, :unexpected_ready}

      {^port, {:exit_status, _}} ->
        {:error, :exited_before_ready}

      {:EXIT, ^port, _} ->
        {:error, :exited_before_ready}
    after
      1_000 ->
        close(port)
        {:error, :ready_timeout}
    end
  rescue
    ErlangError -> {:error, :worker_start_failed}
  end

  defp command(nil, _data), do: {:error, :worker_unavailable}

  defp command(port, data) do
    true = Port.command(port, data)
    :ok
  rescue
    ArgumentError -> {:error, :worker_unavailable}
  end

  defp retire_if_idle(%{draining: nil} = state), do: state

  defp retire_if_idle(%{draining: port} = state) do
    if Enum.any?(state.pending, fn {_id, {worker, _client}} -> worker == port end) do
      state
    else
      close(port)
      %{state | draining: nil}
    end
  end

  defp close(port) do
    Port.close(port)
  rescue
    ArgumentError -> :ok
  end

  defp forget_worker(state, port) do
    pending =
      Map.reject(state.pending, fn
        {id, {^port, client}} ->
          send(client, {:response, "error #{id} worker_exited"})
          true

        _ ->
          false
      end)

    {active, draining} =
      case state do
        %{active: ^port, draining: previous} -> {previous, nil}
        %{draining: ^port} -> {state.active, nil}
        _ -> {state.active, state.draining}
      end

    %{state | active: active, draining: draining, pending: pending}
  end
end
