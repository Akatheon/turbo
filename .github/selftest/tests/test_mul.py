from sample import mul


def test_mul():
    assert mul(2, 3) == 6


def test_mul_zero():
    assert mul(0, 7) == 0
