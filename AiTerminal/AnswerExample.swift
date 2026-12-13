#if os(macOS)
extension Answer.Solution {
    static let attentionExample = Self(
        idea: "离线示例 · 多头注意力把特征拆成多个头，让每个头独立判断当前词应该关注哪些词，最后合并结果。",
        principle: "Q 表示要找什么，K 表示能匹配什么，V 是实际取回的信息。点积越大，匹配度越高。除以 √d 可以避免维度增大时 softmax 过早饱和。",
        steps: [
            "把输入 [B, T, C] 投影为 Q、K、V，拆成 H 个头，每头维度 d = C / H。",
            "计算 Q 与 K 的点积，得到 [B, H, T, T]，沿最后一维归一化后加权求和 V。",
            "将各头拼回 [B, T, C]，再做一次输出投影。"
        ],
        code: """
        import torch.nn as nn

        class MultiHeadAttention(nn.Module):
            def __init__(self, dim, heads):
                super().__init__()
                assert dim % heads == 0
                self.heads = heads
                self.qkv = nn.Linear(dim, 3 * dim)
                self.proj = nn.Linear(dim, dim)

            def forward(self, x):
                B, T, C = x.shape
                H = self.heads
                d = C // H

                def split(t):
                    t = t.reshape(B, T, H, d)
                    return t.transpose(1, 2)

                parts = self.qkv(x).chunk(3, dim=-1)
                q, k, v = map(split, parts)
                scores = q @ k.transpose(-2, -1)
                weights = (scores / d**0.5).softmax(-1)
                out = (weights @ v).transpose(1, 2)
                return self.proj(out.reshape(B, T, C))
        """
    )
}

extension QuestionHistory {
    static func example() -> QuestionHistory {
        let history = QuestionHistory()
        let first = history.add(.screenshot, title: "手写多头注意力", text: "用 PyTorch 手写 Multi-Head Attention，不调用内置注意力算子。")
        first.answer = .solution(.attentionExample)
        let scale = history.add(.speech, title: "为什么除以 √dₖ", text: "为什么要把 Q、K 的点积除以 √dₖ？")
        scale.answer = .solution(.init(idea: "让注意力分数的尺度保持稳定。",
                                       principle: "假设各分量独立、均值为 0、方差为 1，点积的方差为 dₖ。缩放后方差回到 1，能减轻 softmax 饱和。",
                                       steps: [], code: "scores = q @ k.transpose(-2, -1)\nscores = scores / math.sqrt(q.size(-1))"))
        let softmax = history.add(.screenshot, title: "数值稳定的 Softmax", text: "如何避免 softmax 计算时上溢？")
        softmax.answer = .solution(.init(idea: "先减去每行的最大值，再计算指数和归一化。",
            principle: "所有元素减去同一个常数不会改变概率分布，最大的指数项变为 1。",
            steps: [], code: "e = (x - x.amax(-1, keepdim=True)).exp()\np = e / e.sum(-1, keepdim=True)"))
        let mask = history.add(.speech, title: "合并两种掩码", text: "怎样同时使用 causal mask 和 padding mask？")
        mask.answer = .text("如果两个掩码的 True 都表示需要屏蔽，就取并集。在 softmax 前将屏蔽位置赋为负无穷，并单独处理整行被屏蔽的情况。")
        let kv = history.add(.speech, title: "KV Cache 的作用", text: "自回归推理中为什么能缓存 K 和 V？")
        kv.answer = .text("在标准因果注意力中，后续 token 不会改变旧位置的输出。解码时只需把新 token 的键和值追加到缓存，再用当前查询计算注意力。")
        history.select(first)
        return history
    }
}
#endif
