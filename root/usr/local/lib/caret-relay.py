#!/usr/bin/env python3
"""Relays the text caret of a focused editable whose caret events come from a descendant.

Chromium-based clients (QQ) keep focus on a content-editable root and report caret moves on the
paragraph inside it. The Selkies server follows only the focused object's caret, so the viewer's
input method would stay where typing began. This process publishes one focused text object on the
accessibility bus and re-announces such moves from it, answering the server's extents queries with
the paragraph's own.
"""
import os
import subprocess
import sys
import time

import gi

gi.require_version('Atspi', '2.0')
from gi.repository import Atspi, Gio, GLib  # noqa: E402

PATH = '/org/a11y/atspi/accessible/caret_relay'
ROOT = '/org/a11y/atspi/accessible/root'
EVENT = 'org.a11y.atspi.Event.Object'
STATE_EDITABLE, STATE_ENABLED, STATE_FOCUSABLE, STATE_FOCUSED = 7, 8, 11, 12
ROLE_TEXT = 61
MAX_DEPTH = 32

INTERFACES = Gio.DBusNodeInfo.new_for_xml('''<node>
<interface name="org.a11y.atspi.Accessible">
  <property name="Name" type="s" access="read"/><property name="Description" type="s" access="read"/>
  <property name="Parent" type="(so)" access="read"/><property name="ChildCount" type="i" access="read"/>
  <method name="GetState"><arg direction="out" type="au"/></method>
  <method name="GetRole"><arg direction="out" type="u"/></method>
  <method name="GetRoleName"><arg direction="out" type="s"/></method>
  <method name="GetApplication"><arg direction="out" type="(so)"/></method>
  <method name="GetInterfaces"><arg direction="out" type="as"/></method>
  <method name="GetAttributes"><arg direction="out" type="a{ss}"/></method>
</interface>
<interface name="org.a11y.atspi.Text">
  <property name="CaretOffset" type="i" access="read"/><property name="CharacterCount" type="i" access="read"/>
  <method name="GetCharacterExtents"><arg direction="in" type="i"/><arg direction="in" type="u"/>
    <arg direction="out" type="i"/><arg direction="out" type="i"/><arg direction="out" type="i"/><arg direction="out" type="i"/></method>
</interface>
<interface name="org.a11y.atspi.Component">
  <method name="GetExtents"><arg direction="in" type="u"/><arg direction="out" type="(iiii)"/></method>
</interface>
<interface name="org.a11y.atspi.Application">
  <property name="ToolkitName" type="s" access="read"/><property name="Version" type="s" access="read"/>
</interface>
</node>''').interfaces


def bus_address():
    while True:
        out = subprocess.run(['xprop', '-root', 'AT_SPI_BUS'], capture_output=True, text=True).stdout
        if '"' in out:
            return out.split('"')[1]
        time.sleep(2)


class Relay:
    def __init__(self, bus):
        self.bus = bus
        self.focused = None
        self.source = None
        self.offset = 0
        self.announced = False
        for interface in INTERFACES:
            for path in (PATH, ROOT):
                bus.register_object(path, interface, self.call, self.prop, None)

    def emit(self, member, kind, detail1):
        self.bus.emit_signal(None, PATH, EVENT, member,
                             GLib.Variant('(siiva{sv})', (kind, detail1, 0, GLib.Variant('i', 0), {})))

    def extents(self, coord_type):
        # Chromium gives an empty box for the offset past a paragraph's last character and for an empty line.
        coords = Atspi.CoordType(coord_type)
        try:
            r = Atspi.Text.get_character_extents(self.source, self.offset, coords)
            if r.width or r.height:
                return r.x, r.y, r.width, r.height
            if self.offset > 0:
                r = Atspi.Text.get_character_extents(self.source, self.offset - 1, coords)
                if r.width or r.height:
                    return r.x + r.width, r.y, 0, r.height
            r = Atspi.Component.get_extents(self.source, coords)
            return r.x, r.y, 0, r.height
        except (GLib.Error, TypeError, ValueError):
            return 0, 0, 0, 0

    def call(self, _conn, _sender, _path, _iface, method, params, invocation):
        if method == 'GetCharacterExtents':
            reply = GLib.Variant('(iiii)', self.extents(params.unpack()[1]))
        elif method == 'GetExtents':
            reply = GLib.Variant('((iiii))', (self.extents(params.unpack()[0]),))
        elif method == 'GetState':
            bits = 1 << STATE_EDITABLE | 1 << STATE_ENABLED | 1 << STATE_FOCUSABLE
            reply = GLib.Variant('(au)', ([bits | (1 << STATE_FOCUSED if self.announced else 0), 0],))
        elif method == 'GetRole':
            reply = GLib.Variant('(u)', (ROLE_TEXT,))
        elif method == 'GetRoleName':
            reply = GLib.Variant('(s)', ('text',))
        elif method == 'GetApplication':
            reply = GLib.Variant('((so))', ((self.bus.get_unique_name(), ROOT),))
        elif method == 'GetInterfaces':
            reply = GLib.Variant('(as)', ([i.name for i in INTERFACES],))
        elif method == 'GetAttributes':
            reply = GLib.Variant('(a{ss})', ({},))
        else:
            invocation.return_dbus_error('org.freedesktop.DBus.Error.UnknownMethod', method)
            return
        invocation.return_value(reply)

    def prop(self, _conn, _sender, _path, _iface, name):
        return {
            'Name': GLib.Variant('s', ''), 'Description': GLib.Variant('s', ''),
            'Parent': GLib.Variant('(so)', ('', '/org/a11y/atspi/null')), 'ChildCount': GLib.Variant('i', 0),
            'CaretOffset': GLib.Variant('i', self.offset), 'CharacterCount': GLib.Variant('i', self.offset),
            'ToolkitName': GLib.Variant('s', 'caret-relay'), 'Version': GLib.Variant('s', '1'),
        }.get(name)

    def withdraw(self):
        if self.announced:
            self.announced = False
            self.emit('StateChanged', 'focused', 0)

    def on_focus(self, event):
        source = event.source
        if source is None or source.path == PATH:
            return
        if event.detail1:
            self.announced = False
            self.focused = None
        elif source == self.focused:
            self.focused = None
            self.withdraw()

    @staticmethod
    def focused_ancestor(source):
        node = source.get_parent()
        for _ in range(MAX_DEPTH):
            if node is None:
                return None
            states = node.get_state_set()
            if states.contains(Atspi.StateType.FOCUSED):
                return node if states.contains(Atspi.StateType.EDITABLE) else None
            node = node.get_parent()
        return None

    def on_caret(self, event):
        source = event.source
        if source is None or source.path == PATH:
            return
        try:
            if source.get_state_set().contains(Atspi.StateType.FOCUSED):
                if source != self.focused or not self.announced:
                    return
            else:
                focused = self.focused_ancestor(source)
                if focused is None:
                    return
                if focused != self.focused:
                    self.focused, self.announced = focused, False
        except GLib.Error:
            return
        self.source, self.offset = source, event.detail1
        if not self.announced:
            self.announced = True
            self.emit('StateChanged', 'focused', 1)
        self.emit('TextCaretMoved', '', self.offset)


def main():
    address = bus_address()
    os.environ['AT_SPI_BUS_ADDRESS'] = address
    Atspi.init()
    bus = Gio.DBusConnection.new_for_address_sync(
        address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION)
    relay = Relay(bus)
    focus = Atspi.EventListener.new(relay.on_focus)
    focus.register('object:state-changed:focused')
    caret = Atspi.EventListener.new(relay.on_caret)
    caret.register('object:text-caret-moved')
    bus.connect('closed', lambda *_: sys.exit(1))
    print('caret-relay: relaying descendant carets on', address.split(',')[0], flush=True)
    Atspi.event_main()


if __name__ == '__main__':
    main()
