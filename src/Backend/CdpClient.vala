/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Alain M. <https://github.com/alainm23>
 */

/**
 * Chrome DevTools Protocol over --remote-debugging-pipe: every message is JSON followed by a NUL byte.
 */
public class Byte.CdpClient : Object {
    private class PendingCall {
        public SourceFunc callback;
        public bool finished = false;
        public Json.Object? result = null;
        public string? error = null;
        public uint timeout_id = 0;
    }

    public signal void event_received (string method, Json.Object args, string? session_id);
    public signal void closed ();

    public InputStream input_stream { get; construct; }
    public OutputStream output { get; construct; }

    private DataInputStream input;
    private int next_id = 1;
    private HashTable<int, PendingCall> pending = new HashTable<int, PendingCall> (direct_hash, direct_equal);

    public CdpClient (InputStream input_stream, OutputStream output_stream) {
        Object (input_stream: input_stream, output: output_stream);
    }

    construct {
        input = new DataInputStream (input_stream);
    }

    public void start () {
        read_loop.begin ();
    }

    public async Json.Object send (
        string method,
        Json.Object? args = null,
        string? session_id = null,
        uint timeout_seconds = 15
    ) throws Error {
        int id = next_id++;

        var message = new Json.Object ();
        message.set_int_member ("id", id);
        message.set_string_member ("method", method);
        message.set_object_member ("params", args ?? new Json.Object ());
        if (session_id != null) {
            message.set_string_member ("sessionId", session_id);
        }

        var call = new PendingCall ();
        call.callback = send.callback;
        pending[id] = call;

        try {
            write_message (message);
        } catch (Error e) {
            pending.remove (id);
            throw e;
        }

        call.timeout_id = Timeout.add_seconds (timeout_seconds, () => {
            call.timeout_id = 0;
            if (!call.finished) {
                call.finished = true;
                call.error = "Timed out waiting for " + method;
                pending.remove (id);
                call.callback ();
            }
            return false;
        });

        yield;

        if (call.timeout_id != 0) {
            Source.remove (call.timeout_id);
            call.timeout_id = 0;
        }

        if (call.error != null) {
            throw new IOError.FAILED ("%s", call.error);
        }

        return call.result;
    }

    public async Json.Node? evaluate (
        string session_id,
        string expression,
        bool await_promise = true,
        uint timeout_seconds = 15
    ) throws Error {
        var args = new Json.Object ();
        args.set_string_member ("expression", expression);
        args.set_boolean_member ("returnByValue", true);
        args.set_boolean_member ("awaitPromise", await_promise);

        var response = yield send ("Runtime.evaluate", args, session_id, timeout_seconds);

        if (response.has_member ("exceptionDetails")) {
            var details = response.get_object_member ("exceptionDetails");
            string text = details.has_member ("text") ? details.get_string_member ("text") : "error";
            if (details.has_member ("exception")) {
                var exception = details.get_object_member ("exception");
                if (exception.has_member ("description")) {
                    // The description carries the whole JS stack after the first line.
                    text = exception.get_string_member ("description").split ("\n", 2)[0];
                }
            }
            throw new IOError.FAILED ("JS: %s", text);
        }

        var result = response.get_object_member ("result");
        return result.has_member ("value") ? result.get_member ("value") : null;
    }

    private void write_message (Json.Object message) throws Error {
        var node = new Json.Node (Json.NodeType.OBJECT);
        node.set_object (message);

        var generator = new Json.Generator ();
        generator.root = node;
        string text = generator.to_data (null);

        var buffer = new ByteArray ();
        buffer.append (text.data);
        buffer.append ({ 0 });

        size_t written;
        output.write_all (buffer.data, out written);
        output.flush ();
    }

    private async void read_loop () {
        while (true) {
            string? line = null;

            try {
                size_t length;
                line = yield input.read_upto_async ("\0", 1, Priority.DEFAULT, null, out length);
                if (line != null) {
                    // read_upto stops before the NUL terminator without consuming it.
                    input.read_byte ();
                }
            } catch (Error e) {
                warning ("Reading from Chrome failed: %s", e.message);
                break;
            }

            if (line == null) {
                break;
            }

            if (line.length > 0) {
                handle_message (line);
            }
        }

        var calls = new List<PendingCall> ();
        foreach (var call in pending.get_values ()) {
            calls.append (call);
        }
        pending.remove_all ();

        foreach (var call in calls) {
            if (!call.finished) {
                call.finished = true;
                call.error = "Chrome closed the connection";
                call.callback ();
            }
        }

        closed ();
    }

    private void handle_message (string line) {
        var parser = new Json.Parser ();
        try {
            parser.load_from_data (line, -1);
        } catch (Error e) {
            warning ("Invalid JSON from Chrome: %s", e.message);
            return;
        }

        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
            return;
        }

        var object = root.get_object ();

        if (object.has_member ("id")) {
            int id = (int) object.get_int_member ("id");
            var call = pending.lookup (id);
            if (call == null || call.finished) {
                return;
            }

            call.finished = true;
            pending.remove (id);

            if (object.has_member ("error")) {
                call.error = object.get_object_member ("error").get_string_member ("message");
            } else if (object.has_member ("result")) {
                call.result = object.get_object_member ("result");
            } else {
                call.result = new Json.Object ();
            }

            call.callback ();
        } else if (object.has_member ("method")) {
            var args = object.has_member ("params") ? object.get_object_member ("params") : new Json.Object ();
            string? session_id = object.has_member ("sessionId") ? object.get_string_member ("sessionId") : null;
            event_received (object.get_string_member ("method"), args, session_id);
        }
    }
}
