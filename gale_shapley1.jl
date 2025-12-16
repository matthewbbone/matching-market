using Infiltrator
using Random
using Test
using StatsBase
include("structures.jl")

function review(workers, jobs)

    @Threads.threads for j in jobs

        # do nothing if no worker applied
        if length(j.applications) == 0
            continue
        end

        # rank applications including the current match
        apps = union(j.applications, [j.match])
        apps_ranked = [w for w in j.preferences if w in apps]

        # get top application
        top_app = apps_ranked[1]

        if top_app != j.match
            
            # send rejection to current match
            if j.match != 0 
                workers[j.match].match = 0
            end

            # update job match
            workers[top_app].match = j.id
            j.match = top_app

            # update worker application status
            workers[top_app].application = 0

        end

        # send rejection to other applicants
        for app in apps_ranked 
            if app != top_app
                workers[app].application = 0
            end
        end

        j.applications = []
        
    end
end

function apply(workers, jobs)

    applied = 0
    hold = ReentrantLock()
    @Threads.threads for w in workers

        if w.match == 0 && length(w.applications) > 0

            # apply to top job
            w.application = w.applications[1]
            w.applications = copy(w.applications[2:end])
            @lock hold push!(jobs[w.application].applications, w.id)
            
            if applied == 0
                @lock hold applied = 1
            end

        end

    end

    return applied

end

function gale_shapley(workers, jobs, T=10)

    match_series = []
    n_matches = 0

    max_k = maximum([
        maximum([length(j.preferences) for j in jobs]), 
        maximum([length(w.applications) for w in workers])
    ])

    t = 0
    while true

        # workers apply to jobs
        applied = apply(workers, jobs)

        # check for termination
        if applied == 0
            break
        end

        # @infiltrate 
        # jobs review applications
        review(workers, jobs)

        t += 1
        if t == T
            break
        end

        # 
        # push!(match_series, n_matches)

    end

    epsilon = 2*(max_k^2) / (t - 4)
    n_matches = sum([w.match != 0 for w in workers])

    println("$(t) iterations")
    println("$(max_k) is the max degree")
    println("There are $n_matches matches")
    # println("Epsilon: $(round(epsilon, digits=2))")
    # println("There should be at most $(round(epsilon * n_matches)) unstable matches")

    return workers, jobs, n_matches

end

function initialize_network(worker_preferences, job_preferences)

    # create workers
    workers = [
        Worker(i, 0, 0, worker_preferences[i], worker_preferences[i])
        for i in 1:length(worker_preferences)
    ]

    # create jobs
    jobs = [
        Job(i, 0, [], job_preferences[i])
        for i in 1:length(job_preferences)
    ]

    return workers, jobs

end

function search_for_jobs(n_workers, n_jobs, n_potentials)

    worker_preferences = [[] for i in 1:n_workers]
    job_preferences = [[] for i in 1:n_jobs]
    ctr = 0

    while ctr < n_potentials * n_workers

        w = rand(1:n_workers)
        j = rand(1:n_jobs)

        if j in worker_preferences[w]
            continue
        end

        push!(worker_preferences[w], j)
        push!(job_preferences[j], w)
        ctr += 1

    end

    return worker_preferences, job_preferences

end

# worker_preferences_pres = [
#     [2, 1, 3],
#     [5, 3, 2],
#     [3, 2],
#     [4, 3],
#     [1, 3, 2, 4, 5]
# ]

# job_preferences_pres  = [
#     [5, 1],
#     [1, 2, 3, 5],
#     [3, 4, 5, 1, 2],
#     [4, 5],
#     [2, 5]
# ]

# worker_preferences = [
#     [4, 1, 3, 5, 2],
#     [5, 1, 3, 2],
#     [1, 3, 2, 5],
#     [5, 4, 1, 2],
#     [1, 4, 2]
# ]

# job_preferences = [
#     [5, 3, 1, 2, 4],
#     [3, 2, 4, 1, 5],
#     [3, 2, 1],
#     [1, 5, 4],
#     [2, 4, 1, 3]
# ]

# n_workers = 10_000
# n_jobs = 10_000
# n_potentials = 50

# worker_preferences, job_preferences = search_for_jobs(n_workers, n_jobs, n_potentials)
# workers, jobs = initialize_network(worker_preferences, job_preferences)
# workers, jobs, n_matches = gale_shapley(workers, jobs, 6);

