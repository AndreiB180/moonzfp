# moonzfp：用 MoonBit 压缩浮点数组

[English](README.md)

zfp 是劳伦斯利弗莫尔国家实验室的数组压缩格式，常用来压缩仿真结果、气候数据和影像，在 Zarr 和 HDF5 文件里都能见到。moonzfp 用 MoonBit 实现了它，不绑定 C 库，也没有别的依赖，能在 native、wasm、wasm-gc、js 四个后端上运行。压出来的数据和 C 原版、Python 的 zfpy 通用。

## 功能

- 一到四维数组，元素可以是 `Int`、`Int64`、`Float`、`Double`。
- 五种模式，见下面的表。
- 固定码率的数据可以只读一个元素或者一小块，不用全部解压。
- 带文件头和不带文件头都支持。不连续的数组用步长描述。
- 数据有问题时返回错误，不会让程序崩溃。

不做的：并行、显卡版、原版的压缩数组类和命令行工具。

## 安装

    moon add AndreiB180/zfp

在 `moon.pkg` 里引入：

    import {
      "AndreiB180/zfp",
    }

## 最短的用法

`image` 是一张 100 × 80 的图，存成 `Array[Double]`：

    // 每个值的误差不超过 0.001
    let bytes = @zfp.compress(image[:], D2(100, 80), FixedAccuracy(0.001))
    // 类型、形状和模式都写在文件头里
    let back : @zfp.Decompressed[Double] = @zfp.decompress(bytes)

| 模式 | 保证什么 |
| --- | --- |
| `FixedRate(bits)` | 每个值占多少位，压缩后的大小事先就知道 |
| `FixedPrecision(planes)` | 保留多少个位平面，大致对应相对误差 |
| `FixedAccuracy(tolerance)` | 绝对误差的上限，只用于浮点数 |
| `Reversible` | 完全无损 |
| `Expert(limits)` | 直接给出编码器的四个限制 |

每种模式的例子和只读一小块的写法见 [README.md](README.md)。那里的代码是测试的一部分，每次提交都会运行。

## 跑一遍例子

    git clone https://github.com/AndreiB180/moonzfp
    cd moonzfp
    moon update
    moon run examples/zarr
    moon run examples/hdf5

第一个读一份 Zarr 地形数据，344 × 403 个高度，分成 12 块，由 zarr-python 用 zfpy 压缩。它画出地形，再核对全部 138632 个值。第二个读带 zfp 过滤器的 HDF5 文件，通过 `Zz04321/moon-hdf5` 的外接过滤器接口，适配代码约 60 行。两个文件都不是本库写的。

## 怎么确认结果是对的

下面这些每次提交都会在 GitHub 上重跑：

- 原版自带的 432 条校验值。native、wasm、wasm-gc 全部一致。js 一致 424 条，另外 8 条的输入是一种特殊的 NaN，JavaScript 会先把它改掉。
- 和 C 原版对照 20000 组随机数组。19992 组逐字节相同。另外 8 组里有极小的数，C 语言没有规定原版这时的行为。
- 和 zfpy 1.0.1 互换 4000 组随机数组。两边都能读对方写的数据，字节也相同。

自己跑：

    moon test --target native
    moon run --release --target native cmd/conformance

完整的对照步骤、速度，以及和原版不一样的地方，见 [README.md](README.md)。移植时的笔记在 [docs/porting-notes.zh.md](docs/porting-notes.zh.md)。

## 许可证

BSD 3-Clause。zfp 的版权归 Lawrence Livermore National Security, LLC，见 `LICENSE.zfp` 和 `NOTICE.zfp`。
