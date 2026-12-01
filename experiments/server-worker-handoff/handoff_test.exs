ExUnit.start()

defmodule HandoffTest do
  use ExUnit.Case, async: true

  setup do
    v1 = System.fetch_env!("HANDOFF_V1")
    v2 = System.fetch_env!("HANDOFF_V2")
    {:ok, router} = Handoff.start_link({v1, "v1"})

    {:ok, listener} =
      :gen_tcp.listen(0, [
        :binary,
        packet: :line,
        packet_size: 2048,
        active: false,
        ip: {127, 0, 0, 1}
      ])

    {:ok, port} = :inet.port(listener)
    start_supervised!({Task, fn -> Handoff.serve(listener, router) end})

    {:ok, socket} =
      :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, packet: :line, active: false])

    %{router: router, socket: socket, v1: v1, v2: v2}
  end

  test "one TCP connection observes completed, draining and new work", ctx do
    request(ctx.socket, "echo finished old")
    expect(ctx.socket, "reply finished v1 old")

    request(ctx.socket, "hold pending retained")
    expect(ctx.socket, "started pending v1")
    old_port = :sys.get_state(ctx.router).active
    old_monitor = Port.monitor(old_port)
    assert {:os_pid, old_pid} = Port.info(old_port, :os_pid)

    assert :ok = Handoff.switch(ctx.router, ctx.v2, "v2")
    new_port = :sys.get_state(ctx.router).active
    assert {:os_pid, new_pid} = Port.info(new_port, :os_pid)
    assert old_pid != new_pid

    request(ctx.socket, "echo new fresh")
    expect(ctx.socket, "reply new v2 fresh")
    assert Port.info(old_port)

    assert :ok = Handoff.release(ctx.router, "pending")
    expect(ctx.socket, "reply pending v1 retained")
    assert_receive {:DOWN, ^old_monitor, :port, ^old_port, _}, 2_000

    request(ctx.socket, "echo later same socket")
    expect(ctx.socket, "reply later v2 same socket")
  end

  test "a candidate with the wrong readiness identity leaves routing unchanged", ctx do
    request(ctx.socket, "hold pending retained")
    expect(ctx.socket, "started pending v1")
    old_port = :sys.get_state(ctx.router).active

    assert {:error, :unexpected_ready} = Handoff.switch(ctx.router, ctx.v1, "v2")
    assert :sys.get_state(ctx.router).active == old_port

    request(ctx.socket, "echo after original")
    expect(ctx.socket, "reply after v1 original")
    assert :ok = Handoff.release(ctx.router, "pending")
    expect(ctx.socket, "reply pending v1 retained")
  end

  test "an executable that cannot start leaves the connection on v1", ctx do
    assert {:error, :worker_start_failed} = Handoff.switch(ctx.router, ctx.v2 <> ".missing", "v2")
    request(ctx.socket, "echo next original")
    expect(ctx.socket, "reply next v1 original")
  end

  test "a failed v2 returns new work to v1 while v1 is still draining", ctx do
    request(ctx.socket, "hold old survives")
    expect(ctx.socket, "started old v1")
    assert :ok = Handoff.switch(ctx.router, ctx.v2, "v2")

    request(ctx.socket, "hold interrupted new")
    expect(ctx.socket, "started interrupted v2")
    new_port = :sys.get_state(ctx.router).active
    {:os_pid, new_pid} = Port.info(new_port, :os_pid)
    assert {"", 0} = System.cmd("kill", ["-TERM", Integer.to_string(new_pid)])

    expect(ctx.socket, "error interrupted worker_exited")
    assert {:error, :unknown_request} = Handoff.release(ctx.router, "interrupted")
    request(ctx.socket, "echo after rollback")
    expect(ctx.socket, "reply after v1 rollback")
    assert :ok = Handoff.release(ctx.router, "old")
    expect(ctx.socket, "reply old v1 survives")
  end

  defp request(socket, line), do: assert(:ok == :gen_tcp.send(socket, [line, "\n"]))
  defp expect(socket, line), do: assert({:ok, line <> "\n"} == :gen_tcp.recv(socket, 0, 2_000))
end
