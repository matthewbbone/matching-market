export Job, Worker
using Parameters

@with_kw mutable struct Job
    id::Int
    occupation::String
    location::String
    industry::String
    minwage::Float64
    maxwage::Float64
    tasks::Set{String}
    preferences::Vector{Int} = []
    match::Int = 0
    applications::Array{Int, 1} = []
end

@with_kw mutable struct Worker
    id::Int
    occupation::String
    location::String
    industry::String
    reswage::Float64
    tasks::Set{String}
    preferences::Vector{Int} = []
    match::Int = 0
    application::Int = 0
    applications::Array{Int, 1} = []
end