/* Packaging-only static executable: records identity/profile, serves HTTP, exits on TERM. */
#include <arpa/inet.h>
#include <errno.h>
#include <signal.h>
#include <fcntl.h>
#include <sys/select.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

static volatile sig_atomic_t stopped;
static void stop(int signal_number)
{
    (void)signal_number;
    stopped = 1;
}

int main(int argc, char **argv)
{
    const char *profile = NULL;
    int port = 8080;
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--version")) {
            puts("packaging-probe 1.0");
            return 0;
        }
        if (!strncmp(argv[i], "--profile=", 10))
            profile = argv[i] + 10;
        if (!strncmp(argv[i], "--webui-port=", 13))
            port = atoi(argv[i] + 13);
    }
    if (profile) {
        char path[4096];
        snprintf(path, sizeof(path), "%s/identity", profile);
        FILE *file = fopen(path, "a");
        if (!file)
            return 2;
        fprintf(file, "uid=%ld gid=%ld\n", (long)getuid(), (long)getgid());
        fclose(file);
    }
    sigset_t signals, previous;
    sigemptyset(&signals);
    sigaddset(&signals, SIGTERM);
    sigaddset(&signals, SIGINT);
    if (sigprocmask(SIG_BLOCK, &signals, &previous))
        return 3;
    struct sigaction action = {0};
    action.sa_handler = stop;
    sigaction(SIGTERM, &action, NULL);
    sigaction(SIGINT, &action, NULL);
    signal(SIGPIPE, SIG_IGN);
    int server = socket(AF_INET, SOCK_STREAM, 0);
    if (server < 0 || fcntl(server, F_SETFL, O_NONBLOCK) < 0)
        return 3;
    int yes = 1;
    setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in address = {0};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_ANY);
    address.sin_port = htons(port);
    if (bind(server, (void *)&address, sizeof(address)) || listen(server, 8))
        return 4;
    while (!stopped) {
        fd_set readers;
        FD_ZERO(&readers);
        FD_SET(server, &readers);
        int ready = pselect(server + 1, &readers, NULL, NULL, NULL, &previous);
        if (ready < 0 && errno == EINTR)
            continue;
        if (ready < 0)
            return 5;
        int client = accept(server, NULL, NULL);
        if (client < 0) {
            if (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)
                continue;
            return 5;
        }
        const char response[] = "HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nok\n";
        (void)write(client, response, sizeof(response) - 1);
        close(client);
    }
    close(server);
    return 0;
}
