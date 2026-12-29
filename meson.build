project(
  'io.github.alainm23.byte',
  'vala', 'c',
  version: '1.0.1',
  meson_version: '>= 1.0.0',
  license: 'GPL-3.0-or-later'
)

# Schema, gresource, gettext domain and source file names keep this ID in every profile.
base_id = 'io.github.alainm23.byte'

profile = get_option('profile')
# A Devel build gets its own MPRIS name, so it can run next to the stable one.
if profile == 'development'
  application_id = base_id + '.Devel'
  mpris_name = 'org.mpris.MediaPlayer2.byte.Devel'
else
  application_id = base_id
  mpris_name = 'org.mpris.MediaPlayer2.byte'
endif

gnome = import('gnome')
i18n = import('i18n')

add_global_arguments('-DGETTEXT_PACKAGE="@0@"'.format(base_id), language: 'c')

glib_dep = dependency('glib-2.0')
gio_dep = dependency('gio-2.0')
gio_unix_dep = dependency('gio-unix-2.0')
json_dep = dependency('json-glib-1.0')
sqlite3_dep = dependency('sqlite3')
libsoup_dep = dependency('libsoup-3.0')
gdk_pixbuf_dep = dependency('gdk-pixbuf-2.0')
gtk_dep = dependency('gtk4')
libadwaita_dep = dependency('libadwaita-1', version: '>= 1.8.0')

prefix = get_option('prefix')
localedir = prefix / get_option('localedir')

conf_data = configuration_data()
conf_data.set_quoted('APPLICATION_ID', application_id)
conf_data.set_quoted('SCHEMA_ID', base_id)
conf_data.set_quoted('PROFILE', profile)
conf_data.set_quoted('MPRIS_NAME', mpris_name)
conf_data.set_quoted('GETTEXT_PACKAGE', base_id)
conf_data.set_quoted('LOCALEDIR', localedir)
conf_data.set_quoted('VERSION', meson.project_version())

config_file = configure_file(
  configuration: conf_data,
  input: 'src/Config.vala.in',
  output: 'Config.vala'
)

resources = gnome.compile_resources(
  'byte-resources',
  'data' / '@0@.gresource.xml'.format(base_id),
  source_dir: 'data',
  c_name: 'byte'
)

subdir('src')
subdir('data')
subdir('po')

devenv = environment()
devenv.prepend('GSETTINGS_SCHEMA_DIR', meson.project_build_root() / 'data')
meson.add_devenv(devenv)

gnome.post_install(
  glib_compile_schemas: true,
  gtk_update_icon_cache: true,
  update_desktop_database: true,
)
