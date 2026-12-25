// SPDX-License-Identifier: AGPL-3.0-only
#pragma once

#include <flutter_linux/flutter_linux.h>
#include <initializer_list>
#include <gdk/gdkx.h>
#include <X11/keysym.h>

// Wayland uses the desktop portal instead. Only grab our three shortcuts.
class CallKeys {
 public:
  explicit CallKeys(FlView* view) {
    auto messenger = fl_engine_get_binary_messenger(fl_view_get_engine(view));
    g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
    channel_ = fl_method_channel_new(messenger, "org.loungetalk/keys",
                                     FL_METHOD_CODEC(codec));
    fl_method_channel_set_method_call_handler(channel_, Handle, this, nullptr);
  }

  ~CallKeys() {
    Release();
    fl_method_channel_set_method_call_handler(channel_, nullptr, nullptr, nullptr);
    g_object_unref(channel_);
  }

 private:
  FlMethodChannel* channel_;
  Display* display_ = nullptr;
  KeyCode codes_[3] = {};
  bool held_[3] = {};

  static void Handle(FlMethodChannel*, FlMethodCall* call, gpointer data) {
    auto self = static_cast<CallKeys*>(data);
    self->Release();
    bool enable = g_str_equal(fl_method_call_get_name(call), "enable");
    g_autoptr(FlValue) ok = fl_value_new_bool(!enable || self->Grab());
    fl_method_call_respond_success(call, ok, nullptr);
  }

  bool Grab() {
    GdkDisplay* gdk = gdk_display_get_default();
    if (!GDK_IS_X11_DISPLAY(gdk)) return false;
    auto display = GDK_DISPLAY_XDISPLAY(gdk);
    for (int i = 0; i < 3; ++i) {
      codes_[i] = XKeysymToKeycode(display, XK_F8 + i);
      if (!codes_[i]) return false;
    }
    display_ = display;
    gdk_window_add_filter(nullptr, Filter, this);
    gdk_x11_display_error_trap_push(gdk);
    for (auto code : codes_) {
      for (int mask : {0, LockMask, Mod2Mask, LockMask | Mod2Mask}) {
        XGrabKey(display_, code, mask, DefaultRootWindow(display_),
                 False, GrabModeAsync, GrabModeAsync);
      }
    }
    if (gdk_x11_display_error_trap_pop(gdk)) {
      Release();
      return false;
    }
    return true;
  }

  void Release() {
    if (!display_) return;
    gdk_window_remove_filter(nullptr, Filter, this);
    for (int i = 0; i < 3; ++i) {
      held_[i] = false;
      XUngrabKey(display_, codes_[i], AnyModifier, DefaultRootWindow(display_));
    }
    XFlush(display_);
    display_ = nullptr;
  }

  static GdkFilterReturn Filter(GdkXEvent* event, GdkEvent*, gpointer data) {
    auto self = static_cast<CallKeys*>(data);
    auto e = static_cast<XEvent*>(event);
    if (e->type != KeyPress && e->type != KeyRelease) return GDK_FILTER_CONTINUE;
    const char* names[] = {"talk", "mute", "deaf"};
    for (int i = 0; i < 3; ++i) {
      if (self->codes_[i] != e->xkey.keycode) continue;
      bool down = e->type == KeyPress;
      if (!down && XPending(self->display_)) {
        XEvent next;
        XPeekEvent(self->display_, &next);
        if (next.type == KeyPress && next.xkey.time == e->xkey.time &&
            next.xkey.keycode == e->xkey.keycode) return GDK_FILTER_REMOVE;
      }
      if (self->held_[i] != down && (down || i == 0)) {
        fl_method_channel_invoke_method(self->channel_, down ? names[i] : "release",
                                       nullptr, nullptr, nullptr, nullptr);
      }
      self->held_[i] = down;
      return GDK_FILTER_REMOVE;
    }
    return GDK_FILTER_CONTINUE;
  }
};
