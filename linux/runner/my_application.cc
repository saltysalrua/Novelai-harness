#include "my_application.h"

#include <cstring>
#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* system_accent_channel;
  FlMethodChannel* system_proxy_channel;
};

static FlMethodResponse* handle_system_accent_call(GtkWidget* widget,
                                                   FlMethodCall* method_call) {
  const gchar* method = fl_method_call_get_name(method_call);
  if (g_strcmp0(method, "getAccentColor") != 0) {
    return FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  GtkStyleContext* ctx = gtk_widget_get_style_context(widget);
  GdkRGBA rgba;
  gboolean found =
      gtk_style_context_lookup_color(ctx, "theme_selected_bg_color", &rgba) ||
      gtk_style_context_lookup_color(ctx, "accent_bg_color", &rgba);
  if (!found) {
    g_autoptr(FlValue) null_val = fl_value_new_null();
    return FL_METHOD_RESPONSE(fl_method_success_response_new(null_val));
  }
  int64_t r = static_cast<int64_t>(rgba.red * 255.0 + 0.5) & 0xFF;
  int64_t g = static_cast<int64_t>(rgba.green * 255.0 + 0.5) & 0xFF;
  int64_t b = static_cast<int64_t>(rgba.blue * 255.0 + 0.5) & 0xFF;
  int64_t argb = (INT64_C(0xFF) << 24) | (r << 16) | (g << 8) | b;
  g_autoptr(FlValue) result = fl_value_new_int(argb);
  return FL_METHOD_RESPONSE(fl_method_success_response_new(result));
}

static void system_accent_method_call_cb(FlMethodChannel* channel,
                                         FlMethodCall* method_call,
                                         gpointer user_data) {
  GtkWidget* widget = GTK_WIDGET(user_data);
  g_autoptr(FlMethodResponse) response =
      handle_system_accent_call(widget, method_call);
  fl_method_call_respond(method_call, response, nullptr);
}

static gchar* read_gnome_proxy_endpoint(GSettingsSchemaSource* source,
                                        const gchar* schema_id) {
  g_autoptr(GSettingsSchema) schema =
      g_settings_schema_source_lookup(source, schema_id, TRUE);
  if (schema == nullptr) return nullptr;
  g_autoptr(GSettings) settings = g_settings_new(schema_id);
  g_autofree gchar* host = g_settings_get_string(settings, "host");
  gint port = g_settings_get_int(settings, "port");
  if (host == nullptr || host[0] == '\0' || port <= 0 || port > 65535) {
    return nullptr;
  }
  if (strchr(host, ':') != nullptr && host[0] != '[') {
    return g_strdup_printf("[%s]:%d", host, port);
  }
  return g_strdup_printf("%s:%d", host, port);
}

static FlMethodResponse* handle_system_proxy_call(FlMethodCall* method_call) {
  const gchar* method = fl_method_call_get_name(method_call);
  if (g_strcmp0(method, "getSystemProxy") != 0) {
    return FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  g_autoptr(FlValue) map = fl_value_new_map();
  GSettingsSchemaSource* source = g_settings_schema_source_get_default();
  g_autoptr(GSettingsSchema) proxy_schema =
      source != nullptr
          ? g_settings_schema_source_lookup(source, "org.gnome.system.proxy",
                                            TRUE)
          : nullptr;

  if (proxy_schema == nullptr) {
    fl_value_set_string_take(map, "enabled", fl_value_new_bool(FALSE));
    return FL_METHOD_RESPONSE(fl_method_success_response_new(map));
  }

  g_autoptr(GSettings) proxy_settings = g_settings_new("org.gnome.system.proxy");
  g_autofree gchar* mode = g_settings_get_string(proxy_settings, "mode");
  gboolean enabled = FALSE;

  if (g_strcmp0(mode, "manual") == 0) {
    g_autofree gchar* http_proxy =
        read_gnome_proxy_endpoint(source, "org.gnome.system.proxy.http");
    g_autofree gchar* https_proxy =
        read_gnome_proxy_endpoint(source, "org.gnome.system.proxy.https");
    g_autofree gchar* socks_proxy =
        read_gnome_proxy_endpoint(source, "org.gnome.system.proxy.socks");
    if (http_proxy != nullptr) {
      fl_value_set_string_take(map, "httpProxy",
                               fl_value_new_string(http_proxy));
      enabled = TRUE;
    }
    if (https_proxy != nullptr) {
      fl_value_set_string_take(map, "httpsProxy",
                               fl_value_new_string(https_proxy));
      enabled = TRUE;
    }
    if (socks_proxy != nullptr) {
      fl_value_set_string_take(map, "socksProxy",
                               fl_value_new_string(socks_proxy));
      enabled = TRUE;
    }
    g_auto(GStrv) ignore_hosts =
        g_settings_get_strv(proxy_settings, "ignore-hosts");
    if (ignore_hosts != nullptr && ignore_hosts[0] != nullptr) {
      g_autoptr(FlValue) bypass_list = fl_value_new_list();
      for (gchar** p = ignore_hosts; *p != nullptr; ++p) {
        if ((*p)[0] != '\0') {
          fl_value_append_take(bypass_list, fl_value_new_string(*p));
        }
      }
      fl_value_set_string(map, "bypassList", bypass_list);
    }
  } else if (g_strcmp0(mode, "auto") == 0) {
    g_autofree gchar* pac_url =
        g_settings_get_string(proxy_settings, "autoconfig-url");
    if (pac_url != nullptr && pac_url[0] != '\0') {
      fl_value_set_string_take(map, "pacUrl", fl_value_new_string(pac_url));
      enabled = TRUE;
    }
  }

  fl_value_set_string_take(map, "enabled", fl_value_new_bool(enabled));
  return FL_METHOD_RESPONSE(fl_method_success_response_new(map));
}

static void system_proxy_method_call_cb(FlMethodChannel* channel,
                                        FlMethodCall* method_call,
                                        gpointer user_data) {
  g_autoptr(FlMethodResponse) response = handle_system_proxy_call(method_call);
  fl_method_call_respond(method_call, response, nullptr);
}

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "SaltToast");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "SaltToast");
  }

  gtk_window_set_default_size(window, 1280, 720);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->system_accent_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "novelai_harness/system_accent", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->system_accent_channel, system_accent_method_call_cb, window,
      nullptr);

  self->system_proxy_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "novelai_harness/system_proxy", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->system_proxy_channel, system_proxy_method_call_cb, nullptr,
      nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_object(&self->system_proxy_channel);
  g_clear_object(&self->system_accent_channel);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
