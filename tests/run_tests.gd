extends SceneTree
## Headless acceptance entry point:
##   godot --headless --path . --script res://tests/run_tests.gd
## Optional filters:
##   -- --only=gas,terrain

func _initialize() -> void:
	InputSetup.ensure_actions()
	_run.call_deferred()

func _run() -> void:
	var filter := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			filter = arg.trim_prefix("--only=")
	var runner := TestRunner.new()
	print("Deepreach headless acceptance suite")
	print("Revision: %s" % _git_revision())
	await AcceptanceSuite.run_all(runner, self, filter)
	runner.print_summary(GameRules.engine_string())
	quit(1 if runner.failed > 0 else 0)

func _git_revision() -> String:
	var output: Array = []
	var exit_code := OS.execute("git", ["rev-parse", "--short", "HEAD"], output, true)
	if exit_code == 0 and not output.is_empty():
		var rev := String(output[0]).strip_edges()
		var dirty_out: Array = []
		OS.execute("git", ["status", "--porcelain"], dirty_out, true)
		if not dirty_out.is_empty() and not String(dirty_out[0]).strip_edges().is_empty():
			rev += "+working"
		return rev
	return "unknown"
