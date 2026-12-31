from guard import guard, longest_run

LIM = (0, 1000, 100, 4)     # min, max, step, equal samples


def test_rules():
    assert guard([900, 1000, 1020], LIM) == [0, 0, 6]          # the limit itself is allowed
    assert guard([500, 700], LIM) == [0, 8]                    # jump
    assert guard([950, 1200], LIM) == [0, 8]                   # jump beats limit
    assert guard([5] * 5, LIM) == [0, 0, 0, 5, 5]              # stuck from the 4th equal sample
    assert guard([5] * 50, (0, 1000, 100, 0)) == [0] * 50      # stuck check off


def test_longest_run():
    assert longest_run([1, 1, 2, 2, 2, 3]) == 3
