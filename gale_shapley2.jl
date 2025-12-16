using Infiltrator
using Random
using Test

#=
This is an implementation of the Distributed Gale-Shapley 
algorithm presented in:

Ostrovsky, R. and Rosenbaum, W.
"Fast Distributed Almost Stable Matchings" (2015)
=#

mutable struct Worker

    id::Int
    nnodes::Int
    k::Int
    preferences::Array{Int, 1}
    quantiles::Array{Array{Int, 1}, 1}
    match::Int
    acceptances::Array{Int, 1}
    applications::Array{Int, 1}

end

mutable struct Job 

    id::Int
    nnodes::Int
    k::Int
    preferences::Array{Int, 1}
    quantiles::Array{Array{Int, 1}, 1}
    match::Int
    applications::Array{Int, 1}

end

function quantile(preferences, i, k)
    quantile_size = length(preferences) ÷ k
    if i < k
        return preferences[(i - 1) * quantile_size + 1:i * quantile_size]
    else
        return preferences[(i - 1) * quantile_size + 1:end]
    end
end

function initialize_network(worker_preferences, job_preferences, k)

    # number of nodes in the total network
    nnodes = length(worker_preferences) + length(job_preferences)

    # create workers
    workers = [
        Worker(i, nnodes, k, worker_preferences[i], [[]], 0, [], [])
        for i in 1:length(worker_preferences)
    ]

    # create jobs
    jobs = [
        Job(i, nnodes, k, job_preferences[i], [[]], 0, [])
        for i in 1:length(job_preferences)
    ]

    # create quantiles
    for w in workers
        w.quantiles = [quantile(w.preferences, i, k) for i in 1:k]
    end

    for j in jobs
        j.quantiles = [quantile(j.preferences, i, k) for i in 1:k]
    end

    return workers, jobs

end

function set_applications(workers, q)
    for w in workers
        w.applications = w.quantiles[q]
    end
end

function apply(workers, jobs)
    
    hold = ReentrantLock()
    Threads.@threads for w in workers
        for app in w.applications
            if w.match == 0
                @lock hold push!(jobs[app].applications, w.id)
            end
        end
    end
    
end

function reply(jobs, workers, q)

    hold = ReentrantLock()
    Threads.@threads for job in jobs
        accepts = intersect(job.applications, job.quantiles[q])
        for accept in accepts
            @lock hold push!(workers[accept].acceptances, job.id)
        end
    end

end

#= 
This section implements the low-degree bipartite maxmial matching 
sub-routine from the below paper. Since the goal is to apply this
in degree bounded networks, we don't use the combined low-degree + high-degree
subroutines to find the bipartite maximal matching, as was done in
Ostrovsky, R. and Rosenbaum, W. (2015). Additionally, we don't select
arbitrary edges but use the preferences of the workers and jobs to select.

Hanckowiak, M., Karonski, M., and Panconese, A.
"On the Distributed Complexity of Computing Maximal Matchings" (1997)
=#

function low_degree_match(workers, jobs, q)

    matched_workers = []
    matched_jobs = []

    t =  maximum([length(w.applications) for w in workers])
    hold = ReentrantLock()

    for i in 1:t 

        job_proposals = [[] for _=1:length(jobs)]
        job_matches = zeros(Int, length(jobs))

        Threads.@threads for w in workers
            if w.id in matched_workers continue end

            # propose to highest ranked acceptance still in graph
            acceptances = [
                app for app in w.applications 
                if app in w.acceptances && app ∉ matched_jobs
            ]
            if length(acceptances) > 0
                @lock hold push!(job_proposals[acceptances[1]], w.id)
            end

        end
        
        Threads.@threads for j in jobs
            if j.id in matched_jobs continue end

            # match with highest ranked proposal still in graph
            proposals = [
                prop for prop in j.quantiles[q] 
                if prop in job_proposals[j.id] && prop ∉ matched_workers
            ]
            if length(proposals) > 0
                ## TODO: I don't think I need to lock here
                @lock hold job_matches[j.id] = proposals[1]
            end

        end
    
        Threads.@threads for job in 1:length(job_matches)
            if job_matches[job] != 0
                # assign match
                ## TODO: I don't think I need to lock here
                @lock hold workers[job_matches[job]].match = job
                # if matched stop applying
                @lock hold workers[job_matches[job]].applications = []
                @lock hold workers[job_matches[job]].acceptances = []
                
                @lock hold jobs[job].match = job_matches[job]

                # remove matches from further consideration
                @lock hold push!(matched_workers, job_matches[job])
                @lock hold push!(matched_jobs, job)
            end
        end
        
    end
end

### Ending Hanckowiak et al. Section ###

function rejections(workers, jobs, q)

    hold = ReentrantLock()
    Threads.@threads for j in jobs
        if j.match != 0 
            for app in j.applications

                # remove rejected applicants from applicant pool
                for quant in q:j.k
                    ## TODO: I don't think I need to lock here
                    @lock hold j.quantiles[quant] = filter!(x -> x != app, j.quantiles[quant])
                end

                # remove rejected jobs from application pool
                for quant in 1:workers[app].k
                    ## TODO: check to see if this removes from w.applications as well
                    @lock hold workers[app].quantiles[quant] = filter!(x -> x != j.id, workers[app].quantiles[quant])
                end 

                # remove match if they rejected
                if workers[app].match == j.id && j.match != app
                    ## TODO: I don't think I need to lock here
                    @lock hold workers[app].match = 0
                end

            end
        end
    end

end

function quantile_match(workers, jobs, q, k)

    set_applications(workers, q)
    for i in 1:k

        apply(workers, jobs)
        reply(jobs, workers, q)
        # @infiltrate
        low_degree_match(workers, jobs, q)
        # @infiltrate
        rejections(workers, jobs, q)
        # @infiltrate

        # reset acceptance and application pools
        for w in workers
            w.acceptances = []
        end

        for j in jobs
            j.applications = []
        end

    end
end

function almost_stable_matching(worker_preferences, job_preferences, k)

    workers, jobs = initialize_network(worker_preferences, job_preferences, k)
    for q in 1:k
        quantile_match(workers, jobs, q, k)
    end

    return workers, jobs

end

# worker_preferences = [
#     [3, 2, 1, 4],
#     [3, 4, 2, 1],
#     [1, 3, 2, 4],
#     [3, 1, 4, 2]
# ]

# job_preferences = [
#     [4, 2, 1, 3],
#     [3, 4, 1, 2],
#     [4, 1, 3, 2],
#     [2, 4, 3, 1]
# ]

n = 1000

n_workers = n
n_jobs = n

n_worker_prefs = n_jobs
n_job_prefs = n_workers

worker_preferences = [shuffle(1:n_worker_prefs) for i in 1:n_workers]
job_preferences = [shuffle(1:n_job_prefs) for i in 1:n_jobs]

k = 2
workers, jobs = initialize_network(worker_preferences, job_preferences, k)
quantile_match(workers, jobs, 1, k)
# set_applications(workers, jobs, 2)
# apply(workers, jobs)
# reply(jobs, workers, 2)
# low_degree_match(workers, jobs, 2)
# workers, jobs = almost_stable_matching(worker_preferences, job_preferences, k)

@test length(workers) == length(worker_preferences)
@test length(jobs) == length(job_preferences)
# @test workers[1].applications == worker_preferences[1][1:2]
# @test workers[2].applications == worker_preferences[2][1:2]
# @test workers[3].applications == worker_preferences[3][1:2]
# @test workers[4].applications == worker_preferences[4][1:2]
