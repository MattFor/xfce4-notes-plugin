# The sync test drives the tray app on a private X display
xvfb = find_program('Xvfb', required: false)
xdotool = find_program('xdotool', required: false)
dbus_run_session = find_program('dbus-run-session', required: false)
xfconf_query = find_program('xfconf-query', required: false)

if xvfb.found() and xdotool.found() and dbus_run_session.found() and xfconf_query.found()
  test(
    'sync',
    find_program('on-xvfb'),
    args: [files('sync-test.sh'), status_icon],
    timeout: 120,
  )
endif
