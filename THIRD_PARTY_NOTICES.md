# Third-party acknowledgements

Flowatt has no third-party runtime dependencies.

The AppleSMC ABI layout, sensor-key mapping, and fan mode/Ftst protocol were
informed by [Stats](https://github.com/exelban/stats), specifically SMC/smc.swift
and Modules/Sensors/values.swift, consulted 2026-10-29. Flowatt implements its own
bounded controller, decoder, C bridge, and lease protocol. The upstream license
is preserved below for those portions.

MIT License

Copyright (c) 2019 Serhiy Mytrovtsiy
Copyright © 2020–2021 Serhiy Mytrovtsiy (sensor and SMC source headers)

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
