id_conf = configuration_data()
id_conf.set('APP_ID', application_id)

desktop_file = i18n.merge_file(
  input: configure_file(
    input: 'io.github.alainm23.byte.desktop.in',
    output: 'io.github.alainm23.byte.desktop.in',
    configuration: id_conf,
  ),
  output: '@0@.desktop'.format(application_id),
  type: 'desktop',
  po_dir: meson.project_source_root() / 'po',
  install: true,
  install_dir: get_option('datadir') / 'applications',
)

desktop_utils = find_program('desktop-file-validate', required: false)
if desktop_utils.found()
  test('Validate desktop file', desktop_utils, args: [desktop_file])
endif

appstream_file = i18n.merge_file(
  input: configure_file(
    input: 'io.github.alainm23.byte.metainfo.xml.in',
    output: 'io.github.alainm23.byte.metainfo.xml.in',
    configuration: id_conf,
  ),
  output: '@0@.metainfo.xml'.format(application_id),
  po_dir: meson.project_source_root() / 'po',
  install: true,
  install_dir: get_option('datadir') / 'metainfo',
)

appstreamcli = find_program('appstreamcli', required: false)
if appstreamcli.found()
  test('Validate appstream file', appstreamcli,
    args: ['validate', '--no-net', '--explain', appstream_file]
  )
endif

install_data(
  '@0@.gschema.xml'.format(base_id),
  install_dir: get_option('datadir') / 'glib-2.0' / 'schemas',
)

# Lets the uninstalled build find the schema through `meson devenv`.
gnome.compile_schemas(depend_files: files('@0@.gschema.xml'.format(base_id)))

subdir('icons')
