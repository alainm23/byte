sources = [
  'main.vala',
  'Application.vala',
  'MainWindow.vala',
  'Objects/Song.vala',
  'Services/ArtworkCache.vala',
  'Services/Database.vala',
  'Services/LibrarySync.vala',
  'Services/Mpris.vala',
  'Services/Notifications.vala',
  'Services/Player.vala',
  'Views/HomeView.vala',
  'Views/NowPlayingView.vala',
  'Views/OnboardingView.vala',
  'Views/SessionView.vala',
  'Views/SongsView.vala',
  'Widgets/Artwork.vala',
  'Widgets/PlayerBar.vala',
  'Widgets/Sidebar.vala',
  'Widgets/SongRow.vala',
  config_file,
]

backend_sources = files(
  'Backend/Bridge.vala',
  'Backend/CdpClient.vala',
  'Backend/ChromeProcess.vala',
)

executable(
  application_id,
  [sources, backend_sources, 'Backend/Engine.vala', resources],
  dependencies: [glib_dep, gio_dep, gio_unix_dep, json_dep, sqlite3_dep, libsoup_dep, gdk_pixbuf_dep, gtk_dep, libadwaita_dep],
  vala_args: ['--target-glib=2.76'],
  install: true
)
