test_features: test_features.c features.c model_gbt.c features.h model_gbt.h
	$(CC) -std=c11 -O2 -Wall -Wextra -o $@ $(filter %.c,$^) -lm
