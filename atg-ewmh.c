#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/XInput2.h>
#include <X11/extensions/Xfixes.h>
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned long read_cardinal(Display *display, Window root, Atom property,
                                   unsigned long fallback)
{
    Atom type;
    int format;
    unsigned long count, remaining;
    unsigned char *value = NULL;
    if (XGetWindowProperty(display, root, property, 0, 1, False, XA_CARDINAL,
                           &type, &format, &count, &remaining, &value) == Success &&
        type == XA_CARDINAL && format == 32 && count == 1) {
        fallback = *(unsigned long *)value;
    }
    if (value)
        XFree(value);
    return fallback;
}

static void write_names(Display *display, Window root, Atom property, Atom utf8)
{
    XTextProperty names;
    putchar('[');
    if (XGetTextProperty(display, root, &names, property)) {
        if (names.nitems && names.format == 8 &&
            (names.encoding == utf8 || names.encoding == XA_STRING)) {
            const unsigned char *name = names.value;
            const unsigned char *end = name + names.nitems;
            while (name < end) {
                if (name != names.value)
                    putchar(',');
                putchar('"');
                while (name < end && *name) {
                    unsigned char byte = *name++;
                    if (byte == '"' || byte == '\\')
                        putchar('\\');
                    if (byte < 0x20 || (byte >= 0x80 && names.encoding == XA_STRING))
                        printf("\\u%04x", (unsigned int)byte);
                    else
                        putchar(byte);
                }
                putchar('"');
                if (name < end)
                    ++name;
            }
        }
        XFree(names.value);
    }
    putchar(']');
}

static void write_desktop_array(Display *display, Window root, Atom property,
                                unsigned long desktops)
{
    Atom type;
    int format;
    unsigned long count, remaining;
    unsigned char *value = NULL;

    putchar('[');
    if (desktops && desktops <= LONG_MAX &&
        XGetWindowProperty(display, root, property, 0, (long)desktops, False, XA_CARDINAL,
                           &type, &format, &count, &remaining, &value) == Success &&
        type == XA_CARDINAL && format == 32 && count == desktops && !remaining) {
        const unsigned long *counts = (const unsigned long *)value;
        for (unsigned long i = 0; i < count; i++)
            printf("%s%lu", i ? "," : "", counts[i]);
    }
    if (value)
        XFree(value);
    putchar(']');
}

static void watch_desktops(Display *display, Window root, Atom current)
{
    Atom count = XInternAtom(display, "_NET_NUMBER_OF_DESKTOPS", False);
    Atom names = XInternAtom(display, "_NET_DESKTOP_NAMES", False);
    Atom utf8 = XInternAtom(display, "UTF8_STRING", False);
    Atom window_counts = XInternAtom(display, "_D77_WORKSPACE_COUNTS", False);
    Atom urgent = XInternAtom(display, "_D77_WORKSPACE_URGENT", False);
    XSelectInput(display, root, PropertyChangeMask);

    /* A compositing manager owns this selection for as long as it runs. */
    char selection[32];
    snprintf(selection, sizeof selection, "_NET_WM_CM_S%d", DefaultScreen(display));
    Atom compositor = XInternAtom(display, selection, False);
    int fixes_event = -1, fixes_error;
    if (XFixesQueryExtension(display, &fixes_event, &fixes_error))
        XFixesSelectSelectionInput(display, root, compositor,
                                   XFixesSetSelectionOwnerNotifyMask |
                                   XFixesSelectionWindowDestroyNotifyMask |
                                   XFixesSelectionClientCloseNotifyMask);
    else
        fixes_event = -1;

    for (;;) {
        unsigned long desktops = read_cardinal(display, root, count, 0);
        printf("{\"count\":%lu,\"current\":%lu,\"names\":",
               desktops, read_cardinal(display, root, current, UINT32_MAX));
        write_names(display, root, names, utf8);
        printf(",\"windowCounts\":");
        write_desktop_array(display, root, window_counts, desktops);
        printf(",\"urgent\":");
        write_desktop_array(display, root, urgent, desktops);
        printf(",\"composited\":%s}\n",
               XGetSelectionOwner(display, compositor) != None ? "true" : "false");
        if (fflush(stdout) == EOF)
            return;

        XEvent event;
        do {
            XNextEvent(display, &event);
        } while (!(fixes_event >= 0 && event.type == fixes_event + XFixesSelectionNotify) &&
                 (event.type != PropertyNotify ||
                  (event.xproperty.atom != current && event.xproperty.atom != count &&
                   event.xproperty.atom != names && event.xproperty.atom != window_counts &&
                   event.xproperty.atom != urgent)));
    }
}

/* Print the root position of every button press on the display. Raw events
 * report presses on other clients' windows without grabbing the pointer. */
static int watch_presses(Display *display, Window root)
{
    int opcode, first_event, first_error, major = 2, minor = 2;
    if (!XQueryExtension(display, "XInputExtension", &opcode, &first_event, &first_error) ||
        XIQueryVersion(display, &major, &minor) != Success) {
        fputs("atg-ewmh: XInput 2 is not available\n", stderr);
        return EXIT_FAILURE;
    }

    unsigned char bits[XIMaskLen(XI_RawButtonPress)] = {0};
    XISetMask(bits, XI_RawButtonPress);
    XIEventMask mask = {
        .deviceid = XIAllMasterDevices, .mask_len = sizeof bits, .mask = bits
    };
    XISelectEvents(display, root, &mask, 1);

    for (;;) {
        XEvent event;
        XNextEvent(display, &event);
        if (event.type != GenericEvent || event.xcookie.extension != opcode ||
            !XGetEventData(display, &event.xcookie))
            continue;
        int button = ((XIRawEvent *)event.xcookie.data)->detail;
        XFreeEventData(display, &event.xcookie);
        if (button >= 4 && button <= 7) /* wheel */
            continue;

        Window root_window, child;
        int x, y, window_x, window_y;
        unsigned int state;
        if (!XQueryPointer(display, root, &root_window, &child, &x, &y,
                           &window_x, &window_y, &state))
            continue;
        printf("%d %d\n", x, y);
        if (fflush(stdout) == EOF)
            return EXIT_SUCCESS;
    }
}

static int select_desktop(Display *display, Window root, Atom current,
                          unsigned long desktop)
{
    XEvent event = {0};
    event.xclient.type = ClientMessage;
    event.xclient.window = root;
    event.xclient.message_type = current;
    event.xclient.format = 32;
    event.xclient.data.l[0] = desktop;
    event.xclient.data.l[1] = CurrentTime;
    int sent = XSendEvent(display, root, False,
                         SubstructureNotifyMask | SubstructureRedirectMask, &event);
    return sent ? EXIT_SUCCESS : EXIT_FAILURE;
}

int main(int argc, char **argv)
{
    int watch = argc == 2 && strcmp(argv[1], "watch") == 0;
    int presses = argc == 2 && strcmp(argv[1], "presses") == 0;
    if (!watch && !presses && (argc != 3 || strcmp(argv[1], "select") != 0)) {
        fputs("Usage: atg-ewmh watch | presses | select INDEX\n", stderr);
        return EXIT_FAILURE;
    }

    unsigned long desktop = 0;
    if (!watch && !presses) {
        char *end;
        errno = 0;
        desktop = strtoul(argv[2], &end, 10);
        if (argv[2][0] < '0' || argv[2][0] > '9' || *end || errno ||
            desktop >= UINT32_MAX) {
            fputs("atg-ewmh: invalid desktop index\n", stderr);
            return EXIT_FAILURE;
        }
    }

    Display *display = XOpenDisplay(NULL);
    if (!display) {
        fputs("atg-ewmh: could not open the X display\n", stderr);
        return EXIT_FAILURE;
    }

    Window root = DefaultRootWindow(display);
    Atom current = XInternAtom(display, "_NET_CURRENT_DESKTOP", False);
    int status = EXIT_SUCCESS;
    if (watch)
        watch_desktops(display, root, current);
    else if (presses)
        status = watch_presses(display, root);
    else
        status = select_desktop(display, root, current, desktop);

    XCloseDisplay(display);
    return status;
}
