# The sync test drives the tray app on a private X display
xvfb_run = find_program('xvfb-run', required: false)
xdotool = find_program('xdotool', required: false)
dbus_run_session = find_program('dbus-run-session', required: false)
xfconf_query = find_program('xfconf-query', required: false)

if xvfb_run.found() and xdotool.found() and dbus_run_session.found() and xfconf_query.found()
  test(
    'sync',
    xvfb_run,
    args: ['-a', '-s', '-screen 0 1024x768x24', files('sync-test.sh'), status_icon],
    timeout: 120,
  )
endif
