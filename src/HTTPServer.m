// 极简静态文件服务器：只服务 127.0.0.1，一个连接一个线程处理
#import <Foundation/Foundation.h>
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <unistd.h>
#import <pthread.h>
#import <string.h>

@interface HTTPServer : NSObject
@property (nonatomic, copy) NSString *root;
@property (nonatomic, assign, readonly) uint16_t port;
- (BOOL)start:(NSString *)root;
- (void)stop;
@end

static NSString *MimeFor(NSString *path) {
    NSString *ext = path.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"html"]) return @"text/html; charset=utf-8";
    if ([ext isEqualToString:@"js"] || [ext isEqualToString:@"mjs"]) return @"text/javascript; charset=utf-8";
    if ([ext isEqualToString:@"css"]) return @"text/css; charset=utf-8";
    if ([ext isEqualToString:@"json"]) return @"application/json; charset=utf-8";
    if ([ext isEqualToString:@"png"]) return @"image/png";
    if ([ext isEqualToString:@"jpg"] || [ext isEqualToString:@"jpeg"]) return @"image/jpeg";
    if ([ext isEqualToString:@"webp"]) return @"image/webp";
    if ([ext isEqualToString:@"gif"]) return @"image/gif";
    if ([ext isEqualToString:@"svg"]) return @"image/svg+xml";
    if ([ext isEqualToString:@"wav"]) return @"audio/wav";
    if ([ext isEqualToString:@"mp3"]) return @"audio/mpeg";
    if ([ext isEqualToString:@"m4a"]) return @"audio/mp4";
    if ([ext isEqualToString:@"woff2"]) return @"font/woff2";
    if ([ext isEqualToString:@"ttf"]) return @"font/ttf";
    if ([ext isEqualToString:@"wasm"]) return @"application/wasm";
    return @"application/octet-stream";
}

@implementation HTTPServer {
    int _listenFD;
    uint16_t _port;
    BOOL _running;
}

- (uint16_t)port { return _port; }

- (BOOL)start:(NSString *)root {
    self.root = root;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return NO;
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = 0;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) { close(fd); return NO; }
    if (listen(fd, 16) != 0) { close(fd); return NO; }
    socklen_t len = sizeof(addr);
    if (getsockname(fd, (struct sockaddr *)&addr, &len) != 0) { close(fd); return NO; }
    _port = ntohs(addr.sin_port);
    _listenFD = fd;
    _running = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        while (self->_running) {
            int c = accept(self->_listenFD, NULL, NULL);
            if (c < 0) {
                if (!self->_running) break;
                usleep(20000);
                continue;
            }
            NSData *req = [self readRequest:c];
            [self serveRequest:req client:c];
            close(c);
        }
    });
    return YES;
}

- (void)stop {
    _running = NO;
    if (_listenFD > 0) { shutdown(_listenFD, SHUT_RDWR); close(_listenFD); _listenFD = -1; }
}

- (NSData *)readRequest:(int)c {
    NSMutableData *buf = [NSMutableData data];
    char tmp[4096];
    while (buf.length < 16384) {
        ssize_t n = read(c, tmp, sizeof(tmp));
        if (n <= 0) break;
        [buf appendBytes:tmp length:n];
        if ([[[NSString alloc] initWithData:buf encoding:NSUTF8StringEncoding] rangeOfString:@"\r\n\r\n"].location != NSNotFound) break;
    }
    return buf;
}

- (void)send:(int)c status:(int)code text:(NSString *)text type:(NSString *)type body:(NSData *)body {
    NSMutableData *head = [NSMutableData data];
    NSString *h = [NSString stringWithFormat:
        @"HTTP/1.1 %d %@\r\nContent-Type: %@\r\nContent-Length: %lu\r\n"
         "Cache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n",
        code, text, type, (unsigned long)body.length];
    [head appendData:[h dataUsingEncoding:NSUTF8StringEncoding]];
    [head appendData:body];
    const uint8_t *p = head.bytes;
    size_t left = head.length;
    while (left > 0) {
        ssize_t n = write(c, p, left);
        if (n <= 0) break;
        p += n; left -= n;
    }
}

- (void)serveRequest:(NSData *)reqData client:(int)c {
    @autoreleasepool {
        NSString *req = [[NSString alloc] initWithData:reqData encoding:NSUTF8StringEncoding];
        if (req.length == 0) return;
        NSArray *lines = [req componentsSeparatedByString:@"\r\n"];
        NSArray *parts = [lines.firstObject componentsSeparatedByString:@" "];
        if (parts.count < 2) return;
        NSString *method = parts[0];
        NSString *rawPath = parts[1];
        if ([method isEqualToString:@"OPTIONS"]) { [self send:c status:204 text:@"No Content" type:@"text/plain" body:[NSData data]]; return; }
        if (![method isEqualToString:@"GET"] && ![method isEqualToString:@"HEAD"]) {
            [self send:c status:405 text:@"Method Not Allowed" type:@"text/plain" body:[@"no" dataUsingEncoding:NSUTF8StringEncoding]];
            return;
        }
        // 去掉 query 和锚点，做百分号解码
        NSRange q = [rawPath rangeOfString:@"?"];
        if (q.location != NSNotFound) rawPath = [rawPath substringToIndex:q.location];
        rawPath = rawPath.stringByRemovingPercentEncoding ?: rawPath;
        if ([rawPath isEqualToString:@"/"] || rawPath.length == 0) rawPath = @"/index.html";
        if ([rawPath containsString:@".."]) { [self send:c status:403 text:@"Forbidden" type:@"text/plain" body:[NSData data]]; return; }

        NSString *file = [self.root stringByAppendingPathComponent:rawPath];
        NSData *body = [NSData dataWithContentsOfFile:file];
        if (!body) {
            [self send:c status:404 text:@"Not Found" type:@"text/plain" body:[[NSString stringWithFormat:@"404 %@", rawPath] dataUsingEncoding:NSUTF8StringEncoding]];
            return;
        }
        NSString *type = MimeFor(file);
        [self send:c status:200 text:@"OK" type:type body:body];
    }
}

@end
