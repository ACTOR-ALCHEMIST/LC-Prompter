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
#endif
