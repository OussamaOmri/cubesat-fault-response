"""Trees against a small 1D neural network (CNN), trained on the same training segments and scored on the same test segments.
Run ml/train.py first. Needs PyTorch (pip install torch)."""
from pathlib import Path
import numpy as np
import torch
import torch.nn as nn
from sklearn.metrics import average_precision_score
from data import load_segments, load_dataset, split

OUT = Path(__file__).resolve().parent / "out"
LEN = 128                        # the network reads the first 128 samples


def prepare(segments):
    """Each segment scaled to mean 0 and spread 1; a second channel marks which positions hold real samples."""
    x = np.zeros((len(segments), 2, LEN), np.float32)
    for i, v in enumerate(segments):
        v = v[:LEN]
        x[i, 0, :len(v)] = (v - v.mean()) / (v.std() or 1.0)
        x[i, 1, :len(v)] = 1
    return torch.tensor(x)


class Net(nn.Module):
    def __init__(self):
        super().__init__()
        self.layers = nn.Sequential(nn.Conv1d(2, 16, 5, padding=2), nn.ReLU(), nn.Conv1d(16, 32, 5, padding=2), nn.ReLU())
        self.out = nn.Linear(32, 1)

    def forward(self, x):
        h = self.layers(x).masked_fill(x[:, 1:] == 0, -1e9)     # ignore the padding
        return self.out(h.amax(2)).squeeze(1)


def cnn_scores(x_train, y_train, x_test, seed, epochs=60):
    torch.manual_seed(seed)
    net = Net()
    y = torch.tensor(y_train, dtype=torch.float32)
    optimiser = torch.optim.Adam(net.parameters(), lr=3e-3)
    loss = nn.BCEWithLogitsLoss(pos_weight=(y == 0).sum() / (y == 1).sum())   # anomalies are rarer
    for _ in range(epochs):
        for batch in torch.randperm(len(y)).split(64):
            optimiser.zero_grad()
            loss(net(x_train[batch]), y[batch]).backward()
            optimiser.step()
    with torch.no_grad():
        return torch.sigmoid(net(x_test)).numpy()


def report(name, scores, y):
    """Anomalies caught when 5 % of healthy segments raise a false alarm (set on the test scores, only to compare)."""
    limit = np.sort(scores[y == 0])[::-1][int(0.05 * (y == 0).sum())]
    caught = int((scores[y == 1] > limit).sum())
    print(f"{name:12s} caught {caught} of {int(y.sum())}, average precision {average_precision_score(y, scores):.3f}")


def main():
    train, test = split(load_dataset())
    values = {sid: g.value.values for sid, g in load_segments().groupby("segment", sort=False)}
    y = test.anomaly.values
    report("trees", np.load(OUT / "tree_scores.npy"), y)
    x_train, x_test = (prepare([values[s] for s in part.segment]) for part in (train, test))
    for seed in (0, 1, 2):
        report(f"CNN seed {seed}", cnn_scores(x_train, train.anomaly.values, x_test, seed), y)


if __name__ == "__main__":
    main()
