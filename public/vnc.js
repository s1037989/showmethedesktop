function VNC () {
    var vnc = this;

    this.init = function(options) {
        vnc.name   = options.name;
        vnc.width  = options.width;
        vnc.height = options.height;

        vnc.container = $('#container');

        vnc.container.html('');

        vnc.container.append('<div><span id="vnc-name">' + vnc.name + '</span>:<span id="vnc-width">' + vnc.width + '</span>x<span id="vnc-height">' + vnc.height + '</span></div>');
        vnc.container.append('<canvas width="' + vnc.width + '" height="' + vnc.height + '"></canvas>');
        vnc.container.canvas = $('canvas');
        vnc.context = vnc.container.canvas[0].getContext('2d');
        if (!vnc.context) {
            alert('Error: failed to getContext!');
            return;
        }
        vnc.context.fillRect(0, 0, vnc.width, vnc.height);

        vnc.send($.toJSON({"type":"fuq","x":0,"y":0,"width":vnc.width,"height":vnc.height}));

        vnc.bind_mouse_events();
        vnc.bind_keyboard_events();
    };

    this.cleanup = function() {
        if (!vnc.container) {
            return;
        }
        vnc.unbind_mouse_events();
        vnc.unbind_keyboard_events();
    };

    this.requestUpdate = function() {
        vnc.send($.toJSON({"type":"fuq","x":0,"y":0,"width":vnc.width,"height":vnc.height, "incremental":1}));
    };

    this.startTimer = function() {
        console.log('Start timer');
        vnc.timer = setInterval(function () {
            vnc.requestUpdate();
        }, 300);
    };

    this.stopTimer = function() {
        console.log('Stop timer');
        if (vnc.timer) {
            clearInterval(vnc.timer);
        }
    };

    this.bind_keyboard_events = function() {
        var pressed = {};

        // The bundled jQuery 1.4 event object does not copy KeyboardEvent
        // properties such as key/code/repeat, so use the native event.
        function nativeEvent(e) {
            return e.originalEvent || e;
        }

        // Fallback for browsers that do not expose KeyboardEvent.key.
        function keyCodeToKeysym(kc) {
            var map = {
                8: 0xff08,
                9: 0xff09,
                13: 0xff0d,
                16: 0xffe1,
                17: 0xffe3,
                18: 0xffe9,
                19: 0xff13,
                20: 0xffe5,
                27: 0xff1b,
                32: 0x20,
                33: 0xff55,
                34: 0xff56,
                35: 0xff57,
                36: 0xff50,
                37: 0xff51,
                38: 0xff52,
                39: 0xff53,
                40: 0xff54,
                45: 0xff63,
                46: 0xffff,
                91: 0xffeb,
                92: 0xffeb,
                93: 0xffeb,
                144: 0xff7f,
                145: 0xff14,
                186: 0x3b,
                187: 0x3d,
                188: 0x2c,
                189: 0x2d,
                190: 0x2e,
                191: 0x2f,
                192: 0x60,
                219: 0x5b,
                220: 0x5c,
                221: 0x5d,
                222: 0x27
            };

            if (map[kc]) {
                return map[kc];
            }
            if (kc >= 48 && kc <= 57) {
                return kc;
            }
            if (kc >= 65 && kc <= 90) {
                return kc + 32;
            }
            if (kc >= 96 && kc <= 105) {
                return kc - 48;
            }
            if (kc >= 112 && kc <= 123) {
                return 0xffbe + kc - 112;
            }
            if (kc === 106) {
                return 0x2a;
            }
            if (kc === 107) {
                return 0x2b;
            }
            if (kc === 109) {
                return 0x2d;
            }
            if (kc === 110) {
                return 0x2e;
            }
            if (kc === 111) {
                return 0x2f;
            }

            return 0;
        }

        // Convert a browser key event to an X11 keysym.  RFB key events
        // carry keysyms, not JavaScript key codes.
        function keysym(e) {
            var ev  = nativeEvent(e);
            var key = ev.key;

            if (key === undefined || key === 'Unidentified') {
                return keyCodeToKeysym(ev.keyCode || e.which);
            }

            if (key.length === 1) {
                var code = key.codePointAt
                    ? key.codePointAt(0)
                    : key.charCodeAt(0);
                if (code >= 0x20 && code <= 0xff) {
                    return code;
                }
                return 0x01000000 | code;
            }

            var special = {
                'Backspace': 0xff08,
                'Tab': 0xff09,
                'Enter': 0xff0d,
                'Escape': 0xff1b,
                'Delete': 0xffff,
                'Insert': 0xff63,
                'Home': 0xff50,
                'End': 0xff57,
                'PageUp': 0xff55,
                'PageDown': 0xff56,
                'ArrowLeft': 0xff51,
                'ArrowUp': 0xff52,
                'ArrowRight': 0xff53,
                'ArrowDown': 0xff54,
                'CapsLock': 0xffe5,
                'ContextMenu': 0xff67,
                'PrintScreen': 0xff61,
                'ScrollLock': 0xff14,
                'Pause': 0xff13,
                'NumLock': 0xff7f
            };

            if (special[key]) {
                return special[key];
            }

            // Distinguish left and right modifiers where possible.
            var modifiers = {
                'ShiftLeft': 0xffe1,
                'ShiftRight': 0xffe2,
                'ControlLeft': 0xffe3,
                'ControlRight': 0xffe4,
                'AltLeft': 0xffe9,
                'AltRight': 0xffea,
                'MetaLeft': 0xffeb,
                'MetaRight': 0xffec
            };

            if (modifiers[ev.code]) {
                return modifiers[ev.code];
            }

            var generic = {
                'Shift': 0xffe1,
                'Control': 0xffe3,
                'Alt': 0xffe9,
                'Meta': 0xffeb
            };

            if (generic[key]) {
                return generic[key];
            }

            var match = /^F([1-9]|1[0-2])$/.exec(key);
            if (match) {
                return 0xffbe + parseInt(match[1], 10) - 1;
            }

            return 0;
        }

        function keyId(e) {
            var ev = nativeEvent(e);
            return ev.code || ev.key
                || String(ev.keyCode || e.which || '');
        }

        function sendKey(e, down) {
            var id  = keyId(e);
            var sym = keysym(e);

            if (down) {
                if (!sym) {
                    return;
                }

                e.preventDefault();

                // Let the VNC server handle auto-repeat.
                if (nativeEvent(e).repeat || pressed[id] !== undefined) {
                    return;
                }

                pressed[id] = sym;
            }
            else {
                // Always release the same keysym that was pressed, even if
                // Shift or another modifier changed in the meantime.
                if (pressed[id] !== undefined) {
                    sym = pressed[id];
                    delete pressed[id];
                }

                if (!sym) {
                    return;
                }

                e.preventDefault();
            }

            vnc.send($.toJSON({
                "type": "ke",
                "is_down": down ? 1 : 0,
                "key": sym
            }));
        }

        $(document).bind('keydown', function(e) {
            sendKey(e, true);
        });

        $(document).bind('keyup', function(e) {
            sendKey(e, false);
        });

        // Release everything if the window loses focus while keys are down.
        $(window).bind('blur', function() {
            for (var id in pressed) {
                if (pressed.hasOwnProperty(id)) {
                    vnc.send($.toJSON({
                        "type": "ke",
                        "is_down": 0,
                        "key": pressed[id]
                    }));
                }
            }
            pressed = {};
        });
    };

    this.unbind_keyboard_events = function() {
        $(document).unbind('keydown');
        $(document).unbind('keyup');
        $(window).unbind('blur');
    };

    this.currentMouseCoords = function(e) {
        var pos = vnc.container.canvas.offset();

        var x = Math.floor(e.pageX - pos.left);
        var y = Math.floor(e.pageY - pos.top);

        return {"x":x,"y":y};
    };

    this.bind_mouse_events = function() {
        console.log('Binding mouse events');

        vnc.container.bind('mousedown', function(e) {
            var coords = vnc.currentMouseCoords(e);
            vnc.send($.toJSON({"type":"pe","x":coords.x,"y":coords.y,"event":"mousedown"}));
            vnc.requestUpdate();
            vnc.mousedown = true;
        });

        $(document).bind('mouseup', function(e) {
            vnc.mousedown = false;
        });

        vnc.container.bind('mouseup', function(e) {
            vnc.mousedown = false;
            var coords = vnc.currentMouseCoords(e);
            vnc.send($.toJSON({"type":"pe","x":coords.x,"y":coords.y,"event":"mouseup"}));
            vnc.requestUpdate();
        });

        vnc.container.bind('mousemove', function(e) {
            var coords = vnc.currentMouseCoords(e);
            var action = 'mousemove';
            if (vnc.mousedown) {
                action += '+mousedown';
            }
            vnc.send($.toJSON({"type":"pe","x":coords.x,"y":coords.y,"event":action}));
            vnc.requestUpdate();
        });
    };

    this.unbind_mouse_events = function() {
        console.log('UnBinding mouse events');

        vnc.container.unbind('mousedown');

        $(document).unbind('mouseup');

        vnc.container.unbind('mouseup');

        vnc.container.unbind('mousemove');
    };

    this.send = function(message) {
        vnc.onsend(message);
    };

    this.update = function(message) {
        vnc.unbind_mouse_events();

        vnc.stopTimer();

        var x         = message.rectangle.x;
        var y         = message.rectangle.y;
        var width     = message.rectangle.width;
        var height    = message.rectangle.height;
        var encoding  = message.rectangle.encoding;
        var data      = message.rectangle.data;

        console.log("x,y=" + x + ',' + y);

        if (encoding == 'Raw') {
            //var img = vnc.context.createImageData(width, height);
            var img = vnc.context.getImageData(0, 0, width, height);

            for (var j = 0; j < data.length; j++) {
                img.data[j] = data[j];
            }

            vnc.context.putImageData(img, x, y);
        }
        else if (encoding == 'CopyRect') {
            var img = vnc.context.getImageData(data[0], data[1], width, height);
            vnc.context.putImageData(img, x, y);
        }

        vnc.startTimer();

        vnc.bind_mouse_events();
    };
}
