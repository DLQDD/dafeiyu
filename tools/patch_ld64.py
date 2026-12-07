#!/usr/bin/env python3
"""把 ld64 源码里的 dispatch_apply(..., ^(size_t i){...}) 改写成普通 for 循环。
clang 18 在 C++20 + blocks 下解析这种写法会报
"reference to local variable declared in enclosing block literal"。
串行执行对链接器功能没有影响，只是慢一点。"""
import re
import sys
import glob

HEAD = re.compile(
    r'dispatch_apply\s*\(\s*([^,]+?)\s*,\s*DISPATCH_APPLY_AUTO\s*,\s*\^\(size_t\s+(\w+)\)\s*\{'
)


def find_block_end(s, open_idx):
    """open_idx 指向 '{' 之后的位置，返回与之匹配的 '}' 的下标。"""
    depth = 1
    i = open_idx
    n = len(s)
    while i < n:
        c = s[i]
        if c == '"' or c == "'":
            q = c
            i += 1
            while i < n:
                if s[i] == '\\':
                    i += 2
                    continue
                if s[i] == q:
                    break
                i += 1
        elif c == '/' and i + 1 < n and s[i + 1] == '/':
            while i < n and s[i] != '\n':
                i += 1
        elif c == '/' and i + 1 < n and s[i + 1] == '*':
            i += 2
            while i + 1 < n and not (s[i] == '*' and s[i + 1] == '/'):
                i += 1
            i += 1
        elif c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def patch(text):
    count = 0
    pos = 0
    out = []
    while True:
        m = HEAD.search(text, pos)
        if not m:
            out.append(text[pos:])
            break
        out.append(text[pos:m.start()])
        count_expr = m.group(1).strip()
        var = m.group(2)
        out.append('for (size_t {v} = 0; {v} < (size_t)({c}); ++{v}) {{'.format(
            v=var, c=count_expr))
        body_start = m.end()          # 紧跟 '{' 之后
        end = find_block_end(text, body_start)
        if end < 0:
            out.append(text[body_start:])
            break
        out.append(text[body_start:end])
        # end 指向 '}'，后面应当是 ');'
        tail = text[end + 1:end + 40]
        m2 = re.match(r'\s*\)\s*;', tail)
        if m2:
            out.append('}')
            pos = end + 1 + m2.end()
        else:
            out.append('}')
            pos = end + 1
        count += 1
    return ''.join(out), count


def main(root):
    total = 0
    for path in glob.glob(root + '/**/*.cpp', recursive=True):
        src = open(path, encoding='utf-8', errors='replace').read()
        if 'DISPATCH_APPLY_AUTO' not in src:
            continue
        new, n = patch(src)
        if n:
            open(path, 'w', encoding='utf-8').write(new)
            print(f'patched {n}: {path}')
            total += n
    print(f'total dispatch_apply rewritten: {total}')
    return 0 if total else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else '/tmp/cct/cctools/ld64'))
