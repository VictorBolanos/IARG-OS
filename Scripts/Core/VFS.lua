---------------------------------------------------------------------------
-- VFS.lua -- Virtual File System
--
-- Tree of nodes { id, name, type, parent, children, data } kept in memory
-- and written to the FlashMemory by SaveSystem. Names starting with "__"
-- are internal (e.g. the AI session): hidden and not reachable by name.
---------------------------------------------------------------------------

-- BD is a global loaded by IARG-OS.lua
VFS = {}


local root    = nil
local nodeMap = {}
local nextId  = 1

local function newNode(id, name, ntype, parent)
    return { id=id, name=name, type=ntype, parent=parent, children={}, data=nil }
end

function VFS:Init()
    nextId=1; nodeMap={}
    root = newNode(nextId,"root",BD.NT_FOLDER,nil)
    nodeMap[nextId]=root
    nextId=nextId+1
end

function VFS:GetRoot() return root end

-- False once the node (or one of its parents) has been deleted
function VFS:Exists(node)
    return node ~= nil and nodeMap[node.id] == node
end

function VFS:GetChildren(n)
    if not n or n.type~=BD.NT_FOLDER then return {} end
    return n.children
end

---------------------------------------------------------------------------
-- Names

function VFS:IsHidden(node)
    return node ~= nil and node.name:sub(1,2) == "__"
end

-- Returns true, or false plus the reason
function VFS:ValidName(name)
    if not name or name:match("^%s*$") then return false, "empty name" end
    if name == "." or name == ".." or name == "~" then return false, "reserved name: " .. name end
    if name:sub(1,2) == "__" then return false, "names cannot start with __" end
    if name:find('[/\\%*%?"<>|%c]') then return false, 'invalid characters: / \\ * ? " < > |' end
    if #name > BD.VFS_MAX_NAME then return false, "name too long (max " .. BD.VFS_MAX_NAME .. ")" end
    return true
end

-- File type for a name
function VFS:TypeFor(name)
    return name:lower():match("%.cfg$") and BD.NT_CFG or BD.NT_TXT
end

---------------------------------------------------------------------------
-- Create, delete, move

-- Low level: does not check names (internal "__" nodes use it). Returns nil,
-- reason if the parent is not a folder, the name is taken or the disk is full.
function VFS:CreateFile(parent, name, ntype, data)
    if not parent or parent.type~=BD.NT_FOLDER then return nil, "not a folder" end
    if self:FindChild(parent, name) then return nil, "already exists: " .. name end
    if self:CountNodes()>=BD.VFS_MAX_NODES then
        return nil, "disk full: " .. BD.VFS_MAX_NODES .. " items"
    end
    local node=newNode(nextId,name,ntype,parent)
    node.data=data; nodeMap[nextId]=node; nextId=nextId+1
    table.insert(parent.children,node); return node
end

function VFS:CreateFolder(parent, name)
    return self:CreateFile(parent,name,BD.NT_FOLDER,nil)
end

function VFS:Delete(node)
    if not node or not node.parent then return false end
    for i=#node.children,1,-1 do self:Delete(node.children[i]) end
    nodeMap[node.id]=nil
    for i,c in ipairs(node.parent.children) do
        if c==node then table.remove(node.parent.children,i); break end
    end
    return true
end

-- True if node is folder or is inside it
function VFS:IsInside(node, folder)
    while node do
        if node == folder then return true end
        node = node.parent
    end
    return false
end

-- Moves node into newParent (optionally renaming it). Fails if the target is
-- not a folder, already has a child with that name, or is the node itself or
-- one of its descendants.
function VFS:Move(node, newParent, newName)
    if not node or not node.parent then return false, "cannot move root" end
    if not newParent or newParent.type~=BD.NT_FOLDER then return false, "destination is not a folder" end
    if self:IsInside(newParent, node) then return false, "cannot move a folder into itself" end
    newName = newName or node.name
    local existing = self:FindChild(newParent, newName)
    if existing and existing ~= node then return false, "destination already exists" end
    for i,c in ipairs(node.parent.children) do
        if c == node then table.remove(node.parent.children,i); break end
    end
    node.parent = newParent
    node.name = newName
    if node.type ~= BD.NT_FOLDER then node.type = self:TypeFor(newName) end
    table.insert(newParent.children,node)
    return true
end

-- Copies node (and everything inside) into newParent as newName
function VFS:Copy(node, newParent, newName)
    if not newParent or newParent.type~=BD.NT_FOLDER then return nil, "destination is not a folder" end
    if self:IsInside(newParent, node) then return nil, "cannot copy a folder into itself" end
    if self:CountNodes() + self:CountNodes(node) > BD.VFS_MAX_NODES then
        return nil, "disk full: " .. BD.VFS_MAX_NODES .. " items"
    end
    local ntype = node.type == BD.NT_FOLDER and BD.NT_FOLDER or self:TypeFor(newName)
    local copy, err = self:CreateFile(newParent, newName, ntype, node.data)
    if not copy then return nil, err end
    for _,c in ipairs(node.children) do self:Copy(c, copy, c.name) end
    return copy
end

---------------------------------------------------------------------------
-- Paths and queries

function VFS:GetPath(node)
    if not node then return "" end
    if not node.parent then return node.name end
    return self:GetPath(node.parent).."/"..node.name
end

-- Path as the user writes it: "~/docs/a.txt"
function VFS:DisplayPath(node)
    return (self:GetPath(node):gsub("^root", "~"))
end

-- Finds a child node by name in a folder
function VFS:FindChild(folder, name)
    if not folder then return nil end
    for _,c in ipairs(folder.children) do
        if c.name==name then return c end
    end
    return nil
end

-- Child by name; "_" and " " are interchangeable if there is no exact match
local function findLoose(folder, name)
    local n = VFS:FindChild(folder, name)
        or VFS:FindChild(folder, (name:gsub(" ", "_")))
        or VFS:FindChild(folder, (name:gsub("_", " ")))
    if n and not VFS:IsHidden(n) then return n end
    return nil
end

-- Resolves "a/b", "../x", "~/x" and "/x" from the folder cwd.
-- Returns the node, or nil plus the reason.
function VFS:Resolve(path, cwd)
    local node = (path:sub(1,1) == "/") and root or cwd
    for part in path:gmatch("[^/]+") do
        if part == ".." then
            node = node.parent or root
        elseif part == "~" then
            node = root
        elseif part ~= "." then
            if node.type ~= BD.NT_FOLDER then return nil, node.name .. " is not a folder" end
            local child = findLoose(node, part)
            if not child then return nil, "not found: " .. path end
            node = child
        end
    end
    return node
end

-- Splits a path that may not exist yet. Returns the parent folder and the new
-- name, or nil plus the reason. The name is already validated.
function VFS:ResolveNew(path, cwd)
    local dir, name = path:match("^(.*/)([^/]+)/?$")
    if not dir then dir, name = "", path:gsub("/$", "") end
    local parent, err = cwd, nil
    if dir ~= "" then
        parent, err = self:Resolve(dir, cwd)
        if not parent then return nil, err end
    end
    if parent.type ~= BD.NT_FOLDER then return nil, parent.name .. " is not a folder" end
    local ok, why = self:ValidName(name)
    if not ok then return nil, why end
    return parent, name
end

-- Writes text to the file at path, creating it if needed. append adds the
-- text on a new line. Returns the node, or nil plus the reason.
function VFS:Write(path, cwd, text, append)
    local node = self:Resolve(path, cwd)
    if node and node.type == BD.NT_FOLDER then return nil, node.name .. " is a folder" end
    if append and node and node.data and #node.data > 0 then
        text = node.data .. (node.data:sub(-1) == "\n" and "" or "\n") .. text
    end
    if #text > BD.TP_MAX_CHARS then return nil, "too big: " .. #text .. " of " .. BD.TP_MAX_CHARS .. " characters" end
    if node then node.data = text; return node end
    local parent, name = self:ResolveNew(path, cwd)
    if not parent then return nil, name end
    return self:CreateFile(parent, name, self:TypeFor(name), text)
end

-- Calls fn(node, depth) for node and everything inside, skipping hidden nodes
function VFS:Walk(node, fn, depth)
    depth = depth or 0
    if self:IsHidden(node) then return end
    fn(node, depth)
    for _,c in ipairs(node.children) do self:Walk(c, fn, depth + 1) end
end

-- Number of nodes on the disk, or inside node (itself included)
function VFS:CountNodes(node)
    local n = 0
    if node then
        n = 1
        for _,c in ipairs(node.children) do n = n + self:CountNodes(c) end
    else
        for _ in pairs(nodeMap) do n = n + 1 end
    end
    return n
end

-- Bytes of text inside node
function VFS:SizeOf(node)
    local n = node.data and #node.data or 0
    for _,c in ipairs(node.children) do n = n + self:SizeOf(c) end
    return n
end

---------------------------------------------------------------------------
-- Serialization

function VFS:Serialize()
    local list={}
    local function r(node)
        table.insert(list,{
            id=node.id, name=node.name, type=node.type,
            pid=node.parent and node.parent.id or 0,
            data=node.data
        })
        for _,c in ipairs(node.children) do r(c) end
    end
    r(root); return list
end

function VFS:Deserialize(list)
    self:Init()
    if type(list) ~= "table" or #list==0 then return end
    nodeMap = {}; root = nil
    for _,e in ipairs(list) do
        local node=newNode(e.id, e.name, e.type, nil)
        node.data=e.data
        nodeMap[node.id]=node
        if node.id>=nextId then nextId=node.id+1 end
    end
    for _,e in ipairs(list) do
        if e.pid==0 then root=nodeMap[e.id] end
    end
    if not root then self:Init(); return end
    for _,e in ipairs(list) do
        if e.pid~=0 then
            local node = nodeMap[e.id]
            local p = nodeMap[e.pid] or root   -- orphans go to the root
            node.parent=p; table.insert(p.children,node)
        end
    end
end

---------------------------------------------------------------------------

return VFS
