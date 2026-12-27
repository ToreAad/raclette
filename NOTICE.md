# Notices

raclette is under the [MIT license](LICENSE). It is written in Common Lisp and contains no C
code, but much of it is ported from the libraries below, whose licenses ask for the notices
on this page. **It is an altered version of them, is not the original software, and is not
endorsed by their authors.** Thank you to all of them.

| What | By | License | Used for |
|---|---|---|---|
| [raylib](https://github.com/raysan5/raylib) 6.2 | Ramon Santamaria and contributors | zlib | the shape and scope of the package `raclette`; the names and values of its colours |
| [Dear ImGui](https://github.com/ocornut/imgui) 1.93.1, docking | Omar Cornut and contributors | MIT | the package `raclette.ui`; smooth edges made of triangles, in `shapes.lisp` |
| [Clay](https://github.com/nicbarker/clay) 0.14 | Nic Barker | zlib | the package `raclette.layout` |
| [puff.c](https://github.com/madler/zlib/tree/master/contrib/puff) | Mark Adler | zlib | unpacking deflate data, in `deflate.lisp` |
| [stb_truetype.h](https://github.com/nothings/stb) 1.27 | Sean Barrett | MIT, or public domain | filling the outlines of letters, in `truetype.lisp` |
| [Inter](https://rsms.me/inter/) 4.1 | The Inter Project Authors | OFL 1.1 | `assets/InterVariable.ttf` |
| [JetBrains Mono](https://www.jetbrains.com/lp/mono/) 2.304 | The JetBrains Mono Project Authors | OFL 1.1 | `assets/JetBrainsMono-Regular.ttf` |

The two fonts are not under raclette's license but stay under the SIL Open Font License, version
1.1, whose text is in [assets/OFL.txt](assets/OFL.txt). They may be given away and sold as part of
a program, but not sold by themselves.

If you give others a program made with raclette, see "Licenses" in
[docs/shipping.md](docs/shipping.md).

## raylib

The zlib license.

```text
Copyright (c) 2013-2026 Ramon Santamaria (@raysan5)

This software is provided "as-is", without any express or implied warranty. In no event 
will the authors be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose, including commercial 
applications, and to alter it and redistribute it freely, subject to the following restrictions:

  1. The origin of this software must not be misrepresented; you must not claim that you 
  wrote the original software. If you use this software in a product, an acknowledgment 
  in the product documentation would be appreciated but is not required.

  2. Altered source versions must be plainly marked as such, and must not be misrepresented
  as being the original software.

  3. This notice may not be removed or altered from any source distribution.
```

## Dear ImGui

The MIT license.

```text
The MIT License (MIT)

Copyright (c) 2014-2026 Omar Cornut

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Clay

The zlib license.

```text
zlib/libpng license

Copyright (c) 2024 Nic Barker

This software is provided 'as-is', without any express or implied warranty.
In no event will the authors be held liable for any damages arising from the
use of this software.

Permission is granted to anyone to use this software for any purpose,
including commercial applications, and to alter it and redistribute it
freely, subject to the following restrictions:

    1. The origin of this software must not be misrepresented; you must not
    claim that you wrote the original software. If you use this software in a
    product, an acknowledgment in the product documentation would be
    appreciated but is not required.

    2. Altered source versions must be plainly marked as such, and must not
    be misrepresented as being the original software.

    3. This notice may not be removed or altered from any source
    distribution.
```

## puff.c

The zlib license.

```text
Copyright (C) 2002-2013 Mark Adler, all rights reserved

This software is provided 'as-is', without any express or implied
warranty.  In no event will the author be held liable for any damages
arising from the use of this software.

Permission is granted to anyone to use this software for any purpose,
including commercial applications, and to alter it and redistribute it
freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not
   claim that you wrote the original software. If you use this software
   in a product, an acknowledgment in the product documentation would be
   appreciated but is not required.
2. Altered source versions must be plainly marked as such, and must not be
   misrepresented as being the original software.
3. This notice may not be removed or altered from any source distribution.

Mark Adler    madler@alumni.caltech.edu
```

## stb_truetype.h

Used under the first of its two licenses, MIT.

```text
MIT License
Copyright (c) 2017 Sean Barrett
Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:
The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.
THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
