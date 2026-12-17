// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "Tracer.hpp"
#include <cstring>




#include <stdio.h>
#include <exception>

#ifdef DMM

void writedump(const char *txt) {
    static std::string buf;
    buf += txt;
    buf += "\n";
    if (buf.length() > 1000000) {
        Base::WriteDiagnosticFile("bug", buf, true);
        buf.clear();
    }
}
#endif

#if defined _DEBUG || defined _TRACE

#ifdef ENABLE_HISTORY
SDebugCallInfo CDebugTracer::m_history[HISTORY_SIZE];
int CDebugTracer::m_hist_start;
int CDebugTracer::m_hist_end;
#endif

#ifdef _DEBUG
CDText *CDText::first_dtext;

void CDText::Set(const char *text)
{
    m_value = text;
}
CDText::CDText(const char *key, const char *text)
: m_key{key}
, m_value{text}
, m_next{0}
, m_prev{0}
{
}

void CDText::T(const char *key, const char *text)
{
    if (!first_dtext)
    {
        first_dtext = new CDText(key, text);
    }
    else
    {
        CDText *tmp = first_dtext;
        for (;;)
        {
            if (tmp->m_key == key)
            {
                tmp->Set(text);
                break;
            }
            if (!tmp->m_next)
            {
                tmp->m_next = new CDText(key, text);
                tmp->m_next->m_prev = tmp;
                break;
            }
            tmp = tmp->m_next;
        }
    }
}

void CDText::D(const char *key)
{
    CDText *tmp = first_dtext;
    while (tmp)
    {
        if (tmp->m_key == key)
        {
            if (tmp->m_prev)
            {
                tmp->m_prev->m_next = tmp->m_next;
            }
            else
            {
                first_dtext = tmp->m_next;
            }

            if (tmp->m_next)
            {
                tmp->m_next->m_prev = tmp->m_prev;
            }
            delete tmp;

            break;
        }
        tmp = tmp->m_next;
    }
}

void CDText::Get(std::string& out)
{
    std::string res;

    CDText *tmp = first_dtext;
    while (tmp)
    {
        res += utils::format("%s:%s", tmp->m_key.c_str(), tmp->m_value.c_str());
        tmp = tmp->m_next;
        if (tmp)
        {
            res += " / ";
        }
    }

    out = res;
}

#endif

int g_CheckPointNumber;

#define X_ELEM_COUNT(a) (sizeof(a) / sizeof(a[0]))

//-------------------------------------------------------//

#ifdef ENABLE_HISTORY

void CDebugTracer::SaveHistory(void) throw() {
    try {
        std::string text = "begin history ===============================================\n";
        int i = m_hist_start;
        if (i == m_hist_end) text += "empty\n";
        else {
            while (i != m_hist_end) {
                text += m_history[i]._file;
                text += ':';
                text += std::to_string(m_history[i]._line);
                text += '\n';
                i = (i + 1) % HISTORY_SIZE;
            }
            text += "end\n";
        }
        Base::WriteDiagnosticFile("debug_history.txt", text, true);
    } catch (...) { /* Preserve the original failure even if a dump cannot be built. */ }
}

void CDebugTracer::AddHistory() throw() {
    SDebugCallInfo *di = m_history;

#ifdef MSVC7
    di[m_hist_end]._file = m_src_func;
#else
    di[m_hist_end]._file = m_src_file;
#endif
    di[m_hist_end]._line = m_src_line;

    ++m_hist_end;
    if (m_hist_end >= HISTORY_SIZE) {
        m_hist_end = 0;
    }

    if (m_hist_end == m_hist_start) {
        ++m_hist_start;
        if (m_hist_start >= HISTORY_SIZE) {
            m_hist_start = 0;
        }
    }
}

#ifdef HISTORY_PATH_ONLY
void CDebugTracer::DelLastHistory(void) throw() {
    if (m_hist_end != m_hist_start) m_hist_end = (m_hist_end + HISTORY_SIZE - 1) % HISTORY_SIZE;
}
#endif

#endif

void CDebugTracer::StaticInit(void) throw() {
    m_call_trace = 0;

#ifdef ENABLE_HISTORY
    m_hist_start = 0;
    m_hist_end = 0;
#endif

    // The embedding host owns process-wide exception handlers.
}

//===========================================================================//
//                          G L O B A L    V A R I A B L E S

CDebugTracer *CDebugTracer::m_call_trace;

//===========================================================================//
//                          G L O B A L    F U N C T I O N S

#ifdef MSVC7
CDebugTracer ::CDebugTracer(const char *src_file, int src_line, const char *src_func, bool cp) throw()
#else
CDebugTracer ::CDebugTracer(const char *src_file, int src_line, bool cp) throw()
#endif
{

    this->init();

    this->m_src_file = src_file;
    this->m_src_line = src_line;
    this->m_checkpoint = cp;
#ifdef MSVC7
    this->m_src_func = src_func;
#endif

#ifdef ENABLE_HISTORY
    AddHistory();
#endif

    if (this->m_call_trace != 0) {
        m_call_trace->add(this);
    }
    else {
        m_call_trace = this;
    }
#ifdef _TIMING
    m_intime = GetCPUTakt();
#endif
}

CDebugTracer::~CDebugTracer() throw() {
#ifdef HISTORY_PATH_ONLY
    if (!std::uncaught_exceptions()) {
        DelLastHistory();
    }
#endif

    this->m_call_trace = this->m_call_trace->sub(this->m_call_trace->m_prev);
}

//---------------------------------------------------------------------------//

void CDebugTracer ::add(

        CDebugTracer *head) throw() {
    CDebugTracer *p;

    p = this->m_prev;

    this->m_prev = head->m_prev;

    p->m_next = head;

    head->m_prev = p;
}

//---------------------------------------------------------------------------//

CDebugTracer *CDebugTracer ::sub(

        CDebugTracer *item) throw() {
    CDebugTracer *head;
    CDebugTracer *n;
    CDebugTracer *p;

    head = this;
    n = item->m_next;
    p = item->m_prev;

    if (head != item) {
        p->m_next = n;
    }
    else {
        head = n;
    }

    if (n != 0) {
        n->m_prev = p;
    }
    else {
        if (head != 0) {
            head->m_prev = p;
        }
    }

    item->init();

    return head;
}

//---------------------------------------------------------------------------//

const CDebugTracer *CDebugTracer::get_call(const CDebugTracer *item) throw() {
    if (item != 0) {
        if (item != CDebugTracer::m_call_trace) {
            return item->m_prev;
        }

        return 0;
    }
    else {
        return CDebugTracer::m_call_trace ? CDebugTracer::m_call_trace->m_prev : nullptr;
    }
}

#endif  //  #ifdef _DEBUG  //

std::string generate_trace_text(void) {
    std::string call_trace = "call stack:\n";
#ifdef _DEBUG
    const CDebugTracer *item = 0;
    while (true)
    {
        item = CDebugTracer::get_call(item);
        if (item == 0)
        {
            break;
        }
#ifdef MSVC7
        if (item->m_checkpoint)
        {
            call_trace += utils::format("\tcheck point: %s - %i\n", item->m_src_file, item->m_src_line);
        }
        else
        {
            call_trace += utils::format("\t%s - %s\n", item->m_src_file, item->m_src_func);
        }
#else
        if (item->m_checkpoint)
        {
            call_trace += utils::format("\tcheck point: %s - %i\n", item->m_src_file, item->m_src_line);
        }
        else
        {
            call_trace += utils::format("\t%s:%u\n", item->m_src_file, item->m_src_line);
        }
#endif
    }
    call_trace += "\n";
#else
    call_trace += "[unavailable in release]\n";
#endif

    return call_trace;
}
