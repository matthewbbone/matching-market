import random

def gale_shapley(workers_prefs, jobs_prefs):
    """
    Runs the Gale-Shapley algorithm to find a stable matching.

    :param workers_prefs: A list of lists, where workers_prefs[w] is the preference list of worker w.
                          Each preference list is ordered from most preferred job to least preferred.
    :param jobs_prefs: A list of lists, where jobs_prefs[j] is the preference list of job j.
                       Each preference list is ordered from most preferred worker to least preferred.
    :return: A list 'matches' of length len(workers_prefs), where matches[w] = j means
             worker w is matched with job j.
    """

    N = len(workers_prefs)

    # Precompute the "rank" of each worker in each job's preference list
    # rank[j][w] will give the rank of worker w from the perspective of job j
    # Lower rank means higher preference.
    rank = [[0]*N for _ in range(N)]
    for j in range(N):
        for r, w in enumerate(jobs_prefs[j]):
            rank[j][w] = r

    # Initialize all workers and jobs as unmatched
    # matches[w] = j means worker w is matched to job j
    # if matches[w] = -1, worker w is unmatched
    matches = [-1] * N

    # Keep track of which jobs each worker has already proposed to
    # proposed[w][j] will be True if worker w has proposed to job j
    proposed = [[False]*N for _ in range(N)]

    # Count how many unmatched workers remain
    unmatched_workers = list(range(N))  # Initially, all workers are unmatched

    # Gale-Shapley iteration
    while unmatched_workers:
        w = unmatched_workers.pop(0)  # take an unmatched worker

        # Find the first job in w's preference list to whom w has not yet proposed
        for j in workers_prefs[w]:
            if not proposed[w][j]:
                proposed[w][j] = True  # w proposes to j

                # If job j is unmatched, match w and j
                if j not in matches:
                    matches[w] = j
                    break
                else:
                    # job j is currently matched to some other worker w_current
                    w_current = matches.index(j)

                    # Check job j's preference between w_current and w
                    if rank[j][w] < rank[j][w_current]:
                        # j prefers w over its current partner
                        matches[w] = j
                        matches[w_current] = -1
                        unmatched_workers.append(w_current)  # w_current is now unmatched
                        break
                    else:
                        # j prefers the current partner, so w remains unmatched
                        # w will try the next job in the next iteration
                        continue

    return matches

def main():
    # 1) Read N
    N = int(input("Enter N: "))

    # 2) Name workers and jobs (for clarity, we can keep them as indices 0..N-1)
    workers = list(range(N))
    jobs = list(range(N))

    # 3) Generate random preferences
    #    - workers_prefs[w] is a list of length N (all jobs in random order)
    #    - jobs_prefs[j] is a list of length N (all workers in random order)
    workers_prefs = []
    jobs_prefs = []
    for w in workers:
        pref_list = jobs[:]  # copy
        random.shuffle(pref_list)
        workers_prefs.append(pref_list)

    for j in jobs:
        pref_list = workers[:]  # copy
        random.shuffle(pref_list)
        jobs_prefs.append(pref_list)

    # 4) Run Gale–Shapley to find stable matching
    matches = gale_shapley(workers_prefs, jobs_prefs)

    # 5) Print the results
    print("\nStable matching found:")
    for w in range(N):
        print(f"Worker {w} is matched with Job {matches[w]}")

if __name__ == "__main__":
    main()